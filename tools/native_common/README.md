# native_common: what every Hippie native library shares

The BYOND side of a native library, in one crate (2026-12-02): BYOND's values, byondcore's list calls, call_ext's string calls, the
panic guards and pinning. The atmos, lighting, path and map engines, the log writer and the dashboard all use it through a path
dependency:

```toml
[dependencies]
native_common = { path = "../native_common" }
```

Tests: `cargo test --target i686-pc-windows-msvc` in this folder.

## Rules for a new library

Each was learned from a crash, a hang or a silent wrong answer here.

1. **32-bit only.** Build for `i686-pc-windows-msvc`, tests included. Linux: `cargo zigbuild --target i686-unknown-linux-gnu.2.17`
   (see `tools/path_engine/build.sh`).
2. **No byondapi-rs.** BYOND 516.1688 lacks `ByondValue_DecTempRef`: the crate panics at load and the server dies. Use
   `native_common::api::find()` and `lists()`.
3. **Pass turfs, numbers and type paths.** Refs read through the API leak one count each on 516.1688; those three aren't counted.
4. **Never create BYOND values natively.** DM passes an empty list, the library writes into it.
5. **Guard every export**: `guarded_num()` (byondapi exports: -1 error, -2 panic) or `text::guarded()` (string exports). A panic
   across `extern "C"` aborts dd.exe.
6. **Version handshake.** Export an `ENGINE_VERSION`; DM refuses any other and uses its own code. Bump it before building a test DLL.
7. **`pin_self()` before starting a thread or installing a hook.** BYOND unloads every call_ext library on `world.Reboot()`; a
   live thread in the freed DLL crashes dd.exe (rust_g 2026-11-10..14, the dashboard 2026-12-02).
8. **Reset per world.** A pinned DLL outlives the world: its state must start afresh on each new world's setup call.
9. **Threads never call into BYOND.** A thread only works on what DM hands it.
10. **Engine hooks refuse unknown builds** (hippie_prof's `known_builds[]`).
11. **Ship with a switch and a shadow mode**: a world param `on|shadow|off`; on by default only after shadow runs show 0 mismatches.
12. **Never swap a root DLL under a running server.** Build test DLLs under their own name (`-params "<engine>-lib=..."`); a loaded
    root DLL can be renamed aside, then replaced.

When a library faults anyway, hippie_prof's black box (`data/crashes/`) names it: see `tools/hippie_prof/hippie_prof.c`.
