//! The next tick worked out on a thread of its own while the game gets on with the rest of the fire (atmos-engine-pipeline,
//! the off-tick study's first pick: tools/byond_reports/offtick_study.md).
//!
//! At the end of SSair's excited groups step, nothing the engine keeps (Known, World) changes again until the next fire's
//! own_sync() hears what DM did meanwhile. launch() starts the next tick there, on the worker, from what the engine keeps
//! as it is, the same steps own_run() takes: the awake turfs in order, then whatever the tick asks for, as long as the engine
//! has everything for it (a turf it hasn't got air for stops the worker: DM would have had to pack it). The worker only reads
//! Known, World and the Config; it works in a Tick of its own, so the main thread can go on reading the last one (heat through
//! walls reads its archives).
//!
//! Every call that could change what the worker reads first waits for it (lock_settled() in lib.rs): own_sync() at the start
//! of the next turfs stage, normally, by when it's long done. own_sync() then marks the worker's tick wrong if what DM did
//! since touched any turf it read, or woke, slept or removed a turf or let go of a group (pipeline_event_breaks()). The next
//! own_run() takes the worker's tick as its own if nothing marked it, for the same SSair fire and the same planetary mixes;
//! otherwise it runs the tick itself as before. With atmos-engine-pipeline=check it always runs the tick itself and compares
//! the two, tile by tile.
//!
//! The worker never calls BYOND and never takes the state's lock. A panic on it comes back as an error from the next call,
//! which DM's tile_engine_failed() turns into LINDA.

use crate::engine::{Config, Tick};
use crate::world::{Known, World};
use std::collections::HashSet;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{channel, Receiver, Sender};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Instant;

pub const MODE_OFF: u8 = 0;
pub const MODE_CHECK: u8 = 1;
pub const MODE_ON: u8 = 2;

/// Why a worker's tick wasn't used (stats index)
pub const VALID: usize = 0;
pub const INCOMPLETE: usize = 1;
pub const TOUCHED: usize = 2;
pub const EVENT: usize = 3;
pub const OTHER_FIRE: usize = 4;
pub const PLANETARY: usize = 5;

/// pipeline_stats(): what's in Pipe::stats, by index
pub const S_LAUNCHED: usize = 0;
pub const S_READY: usize = 1; // done before it was needed
pub const S_WAITED: usize = 2; // the main thread had to wait for it
pub const S_WAIT_US: usize = 3;
pub const S_WORKER_US: usize = 4;
pub const S_USED: usize = 5;
pub const S_REASONS: usize = 6; // 6..12: VALID, INCOMPLETE, TOUCHED, EVENT, OTHER_FIRE, PLANETARY
pub const S_CHECKED: usize = 12; // check mode: valid worker ticks compared with the tick run in line
pub const S_WRONG_TICKS: usize = 13;
pub const S_WRONG_TILES: usize = 14;
pub const S_CHECKED_INVALID: usize = 15; // ...and the ones marked wrong, for how wrong they'd have been
pub const S_WRONG_TICKS_INVALID: usize = 16;
pub const S_WRONG_TILES_INVALID: usize = 17;
pub const S_LAUNCH_US: usize = 18; // main thread time in launch()
pub const S_TILES: usize = 19; // tiles in the worker ticks taken
pub const STATS: usize = 20;

/// What the worker made of a tick
pub struct Out {
	pub tick: Tick,
	/// It got all the way through without wanting a turf the engine hadn't got everything for
	pub complete: bool,
	/// Every turf it read
	pub read: HashSet<u32>,
	pub us: f64,
}

struct Job {
	config: *const Config,
	known: *const Known,
	world: *const World,
	awake: Vec<u32>,
	planetary: Vec<f64>,
	tick: Tick,
	done: Arc<AtomicBool>,
	reply: Sender<Result<Out, String>>,
}

// The pointers are to the engine's state, which every call that could change it waits for the worker first (lock_settled())
unsafe impl Send for Job {}

#[derive(Default)]
pub struct Pipe {
	pub mode: u8,
	running: Option<(Receiver<Result<Out, String>>, Arc<AtomicBool>)>,
	/// The worker's last tick, once it's been waited for
	pub out: Option<Out>,
	/// Why it can't be used, once something has said
	pub invalid: Option<usize>,
	/// The SSair fire it's for, and the planetary mixes it used
	pub fire: f64,
	pub planetary: Vec<f64>,
	/// Check mode: the worker's tick and whether it was valid, compared once the tick run in line is done
	pub check: Option<(Out, bool)>,
	/// The worker died
	pub error: Option<String>,
	/// A tick to give the next worker, so its lists aren't made again
	pub spare: Option<Tick>,
	pub stats: [f64; STATS],
}

fn worker() -> &'static Mutex<Sender<Job>> {
	static WORKER: OnceLock<Mutex<Sender<Job>>> = OnceLock::new();
	WORKER.get_or_init(|| {
		let (send, receive) = channel::<Job>();
		std::thread::Builder::new()
			.name("hippie_atmos pipeline".into())
			.spawn(move || {
				for job in receive {
					let Job { config, known, world, awake, planetary, mut tick, done, reply } = job;
					let started = Instant::now();
					let result = catch_unwind(AssertUnwindSafe(|| {
						// SAFETY: see Job
						let (config, known, world) = unsafe { (&*config, &*known, &*world) };
						let complete = compute(config, known, world, &awake, &planetary, &mut tick);
						let read = (0..tick.packed() as u32).map(|tile| tick.turf(tile)).filter(|&id| id != u32::MAX).collect();
						(complete, read)
					}));
					let us = started.elapsed().as_secs_f64() * 1e6;
					let message = match result {
						Ok((complete, read)) => Ok(Out { tick, complete, read, us }),
						Err(_) => Err("the pipeline's worker panicked".to_string()),
					};
					done.store(true, Ordering::Release);
					let _ = reply.send(message);
				}
			})
			.expect("couldn't start the pipeline's worker");
		Mutex::new(send)
	})
}

/// own_run()'s tick, on what the engine has. False if it needed a turf it hasn't got everything for.
fn compute(config: &Config, known: &Known, world: &World, awake: &[u32], planetary: &[f64], tick: &mut Tick) -> bool {
	if awake.iter().any(|&id| !known.complete(id)) {
		return false;
	}
	tick.begin(config);
	let mut gases = Vec::new();
	for &id in awake {
		if crate::add_known(tick, known, world, id, true, &mut gases).is_err() {
			return false;
		}
	}
	let mut wanted = Vec::new();
	loop {
		wanted.clear();
		if tick.run(config, planetary, &mut wanted) {
			tick.finish(config);
			return true;
		}
		if wanted.is_empty() {
			return false;
		}
		for &id in &wanted {
			if !known.complete(id) || crate::add_known(tick, known, world, id, false, &mut gases).is_err() {
				return false;
			}
		}
	}
}

impl Pipe {
	/// Starts the next tick on the worker. The caller holds the state's lock, and from here on calls that could change
	/// `config`, `known` or `world` wait for it (settle()).
	pub fn launch(&mut self, config: &Config, known: &Known, world: &World, awake: Vec<u32>, planetary: Vec<f64>, fire: f64) -> Result<(), String> {
		let started = Instant::now();
		self.settle();
		self.drop_out();
		self.invalid = None;
		self.fire = fire;
		self.planetary.clone_from(&planetary);
		let (reply, receive) = channel();
		let done = Arc::new(AtomicBool::new(false));
		let job = Job {
			config,
			known,
			world,
			awake,
			planetary,
			tick: self.spare.take().unwrap_or_default(),
			done: done.clone(),
			reply,
		};
		worker().lock().unwrap_or_else(|poisoned| poisoned.into_inner()).send(job).map_err(|_| "the pipeline's worker is gone".to_string())?;
		self.running = Some((receive, done));
		self.stats[S_LAUNCHED] += 1.0;
		self.stats[S_LAUNCH_US] += started.elapsed().as_secs_f64() * 1e6;
		Ok(())
	}

	/// Waits for the worker, if it's at work
	pub fn settle(&mut self) {
		let Some((receive, done)) = self.running.take() else {
			return;
		};
		let ready = done.load(Ordering::Acquire);
		let started = Instant::now();
		match receive.recv() {
			Ok(Ok(out)) => {
				self.stats[S_WORKER_US] += out.us;
				self.out = Some(out);
			}
			Ok(Err(error)) => self.error = Some(error),
			Err(_) => self.error = Some("the pipeline's worker is gone".into()),
		}
		if ready {
			self.stats[S_READY] += 1.0;
		} else {
			self.stats[S_WAITED] += 1.0;
			self.stats[S_WAIT_US] += started.elapsed().as_secs_f64() * 1e6;
		}
	}

	/// The worker read this turf
	pub fn reads(&self, id: u32) -> bool {
		self.out.as_ref().is_some_and(|out| out.read.contains(&id))
	}

	/// Something DM did means the worker's tick isn't the one the engine would run now
	pub fn invalidate(&mut self, reason: usize) {
		if self.out.is_some() && self.invalid.is_none() {
			self.invalid = Some(reason);
		}
	}

	/// The worker's tick goes, its lists kept for the next one
	pub fn drop_out(&mut self) {
		if let Some(out) = self.out.take() {
			self.spare = Some(out.tick);
		}
		if let Some((out, _)) = self.check.take() {
			self.spare = Some(out.tick);
		}
	}

	/// At the start of a tick (own_run()'s first call): the worker's tick, if there is one, and why it can't be used
	pub fn take(&mut self, fire: f64, planetary: &[f64]) -> Option<(Out, usize)> {
		let out = self.out.take()?;
		let reason = if !out.complete {
			INCOMPLETE
		} else if let Some(reason) = self.invalid {
			reason
		} else if self.fire != fire {
			OTHER_FIRE
		} else if self.planetary.as_slice() != planetary {
			PLANETARY
		} else {
			VALID
		};
		self.invalid = None;
		self.stats[S_REASONS + reason] += 1.0;
		Some((out, reason))
	}
}
