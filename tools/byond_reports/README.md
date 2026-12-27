# BYOND engine findings and their repros

Stand-alone BYOND repros (one folder each, nothing from the project) and what each one found. The deep profile of
`byondcore.dll` behind drafts 6-11 is `tools/byond_audit/FINDINGS.md` (its sampler and patch tools are in that folder).

**Status, 2026-12-04:** kept as a local reference. The user's ruling: no posts or PRs for now. Only finding 1 has
ever been posted (byond.com/forum/post/2992468, 2026-11-02). The forum texts are in `drafts/`, ready if that changes.

Run a repro on each installed BYOND (results land in `results/<name>_<build>.txt`):

    tools/byond_reports/run.sh <name>        # e.g. assoc_key, turf_entry, ref_stall; no name = ref_stall area_scan list_union

`var_read` needs its `build.bat` first, from PowerShell (Git Bash's `cmd //c` doesn't find it).

## What each one found, and what our code does about it

Numbers are 516.1688/1689 on this PC. "Ours" says what the Hippie code does with the finding.

| # | finding | repro | numbers | ours |
|---|---|---|---|---|
| 0, 8 | Strings kept alive in sorted order (ascending ids, "\ref" text, timestamps) grow one long branch in the string tree; every 982 inserts it rebuilds and the server stalls. In play the tree's strcmp is ~5.8% of busy time. | `sorted_strings/`, `string_probe/`, `ref_stall/` | 300,000 sorted: 14.4 us each and 291 stalls (worst 26.7 ms); shuffled: 1 us, none. Deepest node 660 levels in a live round. | Boot stalls come from `SSgarbage.Queue()`'s `"\ref[D]"`; in play ids recycle, so 0 stalls. Timers don't build \ref names (2026-09-29). Avoid keeping long ascending series of strings alive. |
| 1, 5 | `for(x in area)` scans every turf in the world. | `area_scan/` | 200-turf area: 0.3-0.5 ms; a plain list 0.02 ms (780,300 turfs). | Per-area lists where it mattered (posted reply in `drafts/5_area_index_reply.txt`). |
| 2 | Byondapi has no bulk var read; a native read costs what a DM read costs. | `var_read/` | 95 ns a read native, ~84 ns in DM. | Atmos packs turf vars in DM before handing them to `hippie_atmos.dll`. |
| 3 | `|` and `|=` are a counted union (an item ends up max(count in A, count in B) times); the reference says otherwise. | `list_union/` | | Don't rely on `|=` to dedupe a list that already has repeats. |
| 4 | `byondapi.h` still documents temp refs and `ByondValue_DecTempRef()`, which no longer exists. | none | | Our DLLs use their own FFI, not byondapi-rs (see the byondapi note in memory). |
| 6 | A new key in a keyed list, and `key in list`, walk the whole list. Reading or overwriting a key uses the index. | `assoc_key/` | 300,000 keys: new key 63 us, `key in list` 330 us; `!isnull(L[key])` 0.15 us. | Where no stored value is null, `!isnull(L[key])` is the cheap membership test. |
| 7 | Moving onto or off a turf walks the turf's contents chain (a one-way linked list), ~12 ns per movable already there. Not Cross/Uncross. | `turf_entry/` | 20,000 objs on a tile: 240 us a step on and off; 0 objs: 0.5 us. | Piles: anything that reacts to copies of itself is tested as a pile of a few hundred in `tools/mob_storm`. |
| 9 | Inc/DecRefCount pay an SEH frame, a stack cookie and a by-value destructor on every call, even for numbers. | `tools/byond_audit` | ~11% of busy time; a patched stub took it 8.1% to 6.4%. | Nothing DM-side. Ruling 2026-11-16: no hot-patch DLLs at boot. |
| 10 | byondcore isn't built with LTCG/PGO: ~8% in small helpers that aren't inlined. | `tools/byond_audit` | | Nothing DM-side. |
| 11 | Var lookups are binary searches (~15%). | `tools/byond_audit` | A per-type one-entry cache was tried: no gain (memory latency), so the draft is held. | Nothing DM-side. |
| | `animate()` chains on filters break when another object has a filter of the same values ("bad arg name 'size'"). | `filter_animate_clash/` | | Give each object's filters a value that differs. |
| | A `mutable_appearance`'s `render_source` doesn't keep its text alive: it later reads as whatever string reused the slot. | `ma_render_source/` | | Keep render_source names in a static list. |
| | `world.sleep_offline` reads back inverted on 516 (setting it works). | `sleep_offline/` | | Tell "nobody on" from `GLOB.clients`, not from `sleep_offline` (`mc_watchdog.dm`). |

Before claiming a new engine bug: check the reference, then a stand-alone repro that keeps and drops things both ways.
Most first claims here changed on checking (draft 7's Cross/Uncross guess, the "\ref" cause of the string stall).
