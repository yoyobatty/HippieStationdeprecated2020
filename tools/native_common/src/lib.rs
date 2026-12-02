//! What every Hippie native library needs on the BYOND side, in one place (2026-12-02). Before this, six crates (atmos, lighting,
//! path, map, log writer, dashboard) each carried their own copy, and the rules that cost crashes had to be remembered six times:
//! the dashboard never pinned itself and crashed dd.exe on the first page after a reboot.
//!
//! - [`value`]: BYOND's CByondValue and the arguments of a `call_ext("lib", "byond:name")(...)` export. Only numbers, turfs and type
//!   paths ever cross: none of them is reference counted, so a library never has a BYOND reference to release (refs read through the
//!   API leak a count each on 516.1688).
//! - [`api`]: byondcore.dll's functions, looked up by name (GetProcAddress, or dlsym on Linux). No byondapi-rs: 516.1688 lacks
//!   ByondValue_DecTempRef, so that crate panics at load and the server dies.
//! - [`guarded_num`]: runs an export behind catch_unwind (since Rust 1.81 a panic across extern "C" aborts dd.exe) and answers
//!   -1 for an error, -2 for a panic, which DM takes as "use DM's own code".
//! - [`text`]: classic call_ext exports, every argument and answer a string.
//! - [`pin_self`]: keeps the library loaded for good. BYOND unloads every call_ext library on world.Reboot() and at world close; a
//!   thread or hook left running in it then crashes dd.exe. Call it before starting a thread or installing a hook.
//!
//! The rest of the rules (32-bit only, a version handshake, a switch and a shadow mode, never swapping a root DLL under a running
//! server) are in this folder's README.md.

pub mod api;
pub mod text;
pub mod value;

pub use value::ByondValue;

use std::panic::{catch_unwind, AssertUnwindSafe};

/// Runs a byondapi export: its number, or -1 if it returned an error, -2 if it panicked. Either is printed to the server's log as
/// "<lib> <name>: <what>".
pub fn guarded_num(lib: &str, name: &str, call: impl FnOnce() -> Result<f32, String>) -> ByondValue {
	match catch_unwind(AssertUnwindSafe(call)) {
		Ok(Ok(value)) => ByondValue::num(value),
		Ok(Err(error)) => {
			eprintln!("{lib} {name}: {error}");
			ByondValue::num(-1.0)
		}
		Err(_) => {
			eprintln!("{lib} {name}: panicked");
			ByondValue::num(-2.0)
		}
	}
}

/// Keeps the library this is compiled into loaded until the process ends, whatever BYOND unloads. Safe to call more than once.
#[cfg(windows)]
pub fn pin_self() {
	#[link(name = "kernel32")]
	extern "system" {
		fn GetModuleHandleExW(flags: u32, name: *const u16, module: *mut *mut std::ffi::c_void) -> i32;
	}
	const PIN: u32 = 0x1;
	const FROM_ADDRESS: u32 = 0x4;
	let mut module = std::ptr::null_mut();
	unsafe {
		GetModuleHandleExW(PIN | FROM_ADDRESS, pin_self as *const u16, &mut module);
	}
}

/// On Linux BYOND's unloading hasn't been checked; nothing is pinned there
#[cfg(not(windows))]
pub fn pin_self() {}

#[cfg(test)]
mod tests {
	use super::*;

	#[test]
	fn guarded_num_answers() {
		assert_eq!(guarded_num("t", "ok", || Ok(3.0)).as_f32(), 3.0);
		assert_eq!(guarded_num("t", "error", || Err("no".into())).as_f32(), -1.0);
		assert_eq!(guarded_num("t", "panic", || panic!("boom")).as_f32(), -2.0);
	}

	#[test]
	fn pinning_twice_is_fine() {
		pin_self();
		pin_self();
	}
}
