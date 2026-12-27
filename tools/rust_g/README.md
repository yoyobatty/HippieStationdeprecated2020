# Our rust_g patches

`rust_g.dll` at the repo root is rust-g 7.1.0 (`RUST_G_VERSION` in `dependencies.sh`), i686, with the three patches in
`patches/` on top. The same commits are branches on github.com/yoyobatty/rust-g: `pin-module-on-windows`, `catch-panics`,
`job-pool` (needs the pin), and `hippie-7.1.0` with all three.

**Status, 2026-12-04:** no upstream PRs for now (the user's ruling). `pr_drafts/` holds the PR texts, ready if that changes;
the reasons and the measurements from them are below.

## Rebuild

    git clone https://github.com/tgstation/rust-g && cd rust-g && git checkout 7.1.0
    git am <repo>/tools/rust_g/patches/*.patch
    cargo build --target i686-pc-windows-msvc --locked --release      # Rust 1.93.1 or newer

Copy `target/i686-pc-windows-msvc/release/rust_g.dll` to the repo root. Linux servers use the plain release .so.

## The patches

**0001 Pin the dll.** BYOND unloads every `call_ext` dll (`FreeLibrary`) on `world.Reboot()` and on a world stop, but
threads rust-g started keep running in the freed range: rayon's global pool (iconforge spritesheets, cellular/worley
noise, the cave generator) never exits, and jobs, http and redis_pubsub threads can outlive a world too. Once the memory
is reused and a thread wakes, Dream Daemon crashes with faulting module `rust_g.dll_unloaded`. Ours crashed this way 9
times in 5 days (2026-11-10..14). A `DllMain` now pins the module on `DLL_PROCESS_ATTACH`
(`GetModuleHandleExW(PIN | FROM_ADDRESS)`), so it stays loaded until the process exits and the next world reuses the same
rayon pool. Side effects: rust-g statics (open log files, SQL connections) last as long as the DD process, and the dll
stays locked until DD closes. Checked with a Python host that loads, calls `cnoise_generate`, frees and reuses the range:
7.1.0 segfaults within a second (2 of 6 even without the reuse), the patched dll stays up. Our own DLLs pin the same way
through `tools/native_common` (`pin_self()`).

**0002 Catch panics.** Since Rust 1.81 a panic that unwinds out of an `extern "C"` function aborts the whole process, and
`byond_fn!` didn't catch them (only iconforge and sqlite did). Every export now runs through `catch_panic`: DM gets
`Panic during function execution: <message>` back and the next call works. The panic hook is installed by both arms of
the macro, so `rustg-panic.log` gets written whatever was called first. Costs nothing measurable (100,000 `get_version`
calls: 30.1 ms before, 29.4 after).

**0003 Job thread pool.** Every async job (http, sql, iconforge, unzip, sqlite) and every `http_request_fire_and_forget`
started its own OS thread, on BYOND's main thread. Jobs now run on a pool in `jobs.rs`: a free waiting thread takes the
job, else a new one starts (so a hung request never blocks the others); a thread idle for 60 s exits; a panicking job
still reports `JOB PANICKED`. Main-thread time per 1,000 calls, median of 15 rounds: starting async jobs 37.6 to 19.1 ms,
fire-and-forget 27.2 to 3.3 ms. Spritesheets built with iconforge came out the same.

The main value of all three is no crashes; the speed gain is small.
