# Platforms and findings

## Releases and inputs

| Release | Dumps in the library | Input the player provides | Engine needed |
| --- | --- | --- | --- |
| `wii-us` | `RT4EAF` rev 0 | extracted game | `gcrecomp` plus Wii (see below) |
| `wii-eu` | `RT4PAF` rev 0 (En, Fr, De, Es, It) | extracted game | as above |
| `wii-jp` | `RT4JAF` rev 0 and rev 1 | extracted game | as above |
| `ps3-us`, `ps3-eu` | one PKG each (`UP0700-NPUB31194_00-…`, `EP0700-NPEB01388_00-…`) | decrypted game | Cell PPU and SPU, RSX: not started |

Policy: docs/adr/0001. The `.rap` files next to the PKGs are not used by anything in this repository.

## Wii: findings (all four dumps, extracted with `nodtool` 1.4.4 in a scratch directory)

Verified by `nodtool verify`: each RVZ is lossless and matches Redump (`dumps.toml`, `sha1`).

- One static executable per release, `sys/main.dol`, entry `0x8000403C` on all four. No `.rel` or `.rso` anywhere in `files/`.
- Memory image `0x80004000` to about `0x8059xxxx` (USA, 5.85 MB incl. BSS); everything is in MEM1 range. Not checked: any use of MEM2 (`0x90000000`) at run time.
- Sizes: USA `main.dol` 4 011 616 bytes, Europe 6 624 160 (five languages in the executable), Japan rev 0 3 758 400, rev 1 3 758 592 (a 192-byte difference: a patch, not a rebuild).
- `gcrecomp_recompiler --stats` (function discovery only, nothing generated) runs on all four without error:

| Release | Functions | Basic blocks | Instructions |
| --- | --- | --- | --- |
| USA | 8 445 | 129 810 | 828 507 |
| Europe | 8 463 | 130 605 | 867 148 |
| Japan rev 0 | 8 408 | 128 851 | 821 599 |
| Japan rev 1 | 8 410 | 128 869 | 821 796 |

- SDK (strings in the USA DOL): Revolution SDK, modules AI, AX, CARD, DSP, DVD, EXI, GX, HBM, KPAD, NAND, OS, PAD, SC, SI, THP, VI, WPAD, NWC24 (WiiConnect24 shutdown), MetroTRK. OS built 2008-01-30, GX, NAND, WPAD 2007-12-11, HBM (Home Button Menu) 2008-06-16.
- Data (`files/`, USA): 13 390 files, 3.85 GB: `Sound/ToSM.brsar` and 10 460 `.brstm` streams, `Movie/*.thp` (four), TPL textures, `Map`, `Char`, `BATTLE`, `EvMotion`, `Chat`, `Effect`, `HomeButton2`. Europe ships per-language `strap*` and `menu_tex.*` files (17 554 files).
- `gcrecomp` has the Gekko recompiler, GX, AX/DSP, DVD, CARD and PAD HLE. Missing for this game: Wii Remote (WPAD/KPAD, the game asks for rumble and Wii Remote features), NAND (save data, "Wii system memory" messages), SC (system config: language, aspect ratio), HBM, NWC24 stubs, MEM2, and the Wii DVD path (no GameCube disc layout: `common`'s `GcmImage` is GameCube only). Nothing of this is implemented yet.

## Wii USA: generated code (`scripts/regen.sh`, no symbols)

`scripts/regen.sh` (game folder in `extracted/wii-us`, output in the git-ignored `generated/rt4eaf`) runs `gcrecomp_recompiler` on `sys/main.dol`: 8 445 functions in 43 `recomp_NNNN.cpp` files plus `recomp_funcs.h`, `recomp_common.h` and `recomp_register.cpp`, 68 MB, under one second. `--check` compiles every file with `g++ -std=c++20 -fsyntax-only` against `gcrecomp/include`: 0 failing files (8.5 s, 4 jobs). Syntax only: nothing is linked or run.

What the generator did not translate (counted in the output):
- 48 words `0x00000000` in the code range: padding, not instructions.
- 1 `dcbz_l` (`0x10061FEC` at `0x8011A94C`, primary opcode 4, xo 1014, Gekko locked-cache zeroing), printed as `ps_???`.
- `mtspr` to supervisor registers, emitted as comments: DSISR, DAR, SRR0/1, SPRG0-3, EAR, the BATs 0-7 (528-543, 560-575) and others. They configure the MMU in OS start-up; the runtime's flat memory makes them irrelevant unless the game reads them back.
- gcrecomp's `srawi` by 31 emits `(1 << 31) - 1`, signed overflow (a warning, `-Woverflow`), correct with GCC today but undefined behaviour. Fix belongs in `gcrecomp`.

No symbol file exists yet, so the generated code names no SDK function and no `lookup_os_func` replacement is bound: the Revolution OS, DVD, VI and GX code would be recompiled as the game's own and run against emulated hardware registers.

## Wii USA: boot state (`tosdnw_boot`, headless-capable harness in `src/main.cpp`)

Done in `gcrecomp` (branch `wii-mem2`; tests `memory_mem2_test`, `ios_test`, 41 of 41 pass):
- **MEM2**: one host span with MEM1 at offset 0 and MEM2 at `0x10000000`, the Wii's own physical map: cached `0x90000000`, uncached `0xD0000000`; `GameConfig.mem2_size` writes the Wii low memory (MEM1/MEM2 sizes and arenas, IOS heap, clocks 729/243 MHz).
- **Hollywood IPC and an IOS**: the game's own SDK code runs unchanged against `PPCMSG/PPCCTRL/ARMMSG` and `HW_PPCIRQFLAG/MASK` (both at `0xCD000000` and `0xCD800000`); requests are decoded from MEM2 and run against devices: `/dev/di` (serves the extracted disc through its FST, so the SDK's DVD code runs natively), `/dev/es`, `/dev/fs` plus NAND files on a host folder with a generated `SYSCONF`, `/dev/stm/*`, and a Bluetooth controller that never pairs. The scheduler takes a device interrupt so the IPC handler runs when every thread is blocked.
- `0xCD00xxxx` mirrors of VI, PI, DSP, SI, EXI and AI fold onto `0xCC00xxxx`.
- Wii Remote library HLE by name: `WUDInit`, `WPADInit`, `KPADInit` do nothing; `KPADRead` returns 0 samples; `WPADProbe` reports no controller.

Symbols (`symbols/rt4eaf.csv`, 297 names): `tools/sdk-identify` with Twilight Princess, Wind Waker (both PAL GameCube, decomp symbols) and the Tales of Symphonia French names as references (395 named, references agree on 152 of 155 shared addresses, layout pairings dropped), plus 12 hand names with their evidence in `symbols/rt4eaf.manual.csv`. `scripts/build-symbols.sh` merges them and removes the `DVD*` names: the GameCube runtime replaces those with host code that cannot serve a Wii (the SDK's DVD layer talks to `/dev/di`).

What the USA build does today (headless run, 30 s): `_start`, OS and exception tables, IPC to `/dev/stm/*`, `/dev/es` (title id, data directory), `SYSCONF` read through `/dev/fs`, `/dev/di` opened, GX initialised, the 14 interrupt handlers registered, the memory manager creates its five heaps (MEM1 18.7 MB, MEM2 3 + 18 + 30 + 3.8 MB) and allocates, the home-button-menu archive `HomeButton2/homeBtn_ENG.arc` is read from the disc through `/dev/di` at its FST offset.

It then goes wrong in the first file-system calls. The runtime prints `[Memory] Bad address` for values that are instruction words (`0x4E80042D`, `0x7CBD2B78`, `0x3DCC5895`, ...): code is read as pointers, first around `DVDConvertPathToEntrynum` (`0x80127CDC`, which reads the FST through `[0x80000038]` and the SDK's `FstStart`). In the home-button-menu setup (`func_80087458`, `HBMInit` at `0x801AA348`) the callee-saved `r29`, which the code loads with `0x804D72E8`, holds `0x7CDE3378` (an instruction word) by the time of the call, so `HBMInit` gets `r3 = 0x7CDE5748` instead of the `HBMDataInfo` at `0x804D96B8`; its allocator global (`0x803CAD44`) is then still 0 and the allocator loop spins. All heap allocations before succeed (gdb: heaps `0x91234000`, `0x805A9020`, `0x93034000`). So the fault is upstream of the menu: a register or memory value corrupted by an earlier call (candidates: how the FST pointer reaches the SDK, a translation of a callee-saved-register helper, a name bound to a replacement that does not fit). The screen stays black (3 frames presented).

Narrowed down further (gdb, hardware watch on the context): `r29` is correct on entry to `func_80086F60` and wrong on return. It is changed to `0x7CDE3378` by the `lmw r23,0x1c(r1)` at `0x80081CE8` in `func_80081AB4` (the 10-argument file-open function called at `0x8008728C`), which reloads it from the stack slot `0x805A8CBC` that the entry `stmw` filled with the right value `0x804D72E8`; a runtime watch on that slot sees no other write. Either `r1` is not what the function left it at when it reaches `lmw` (a callee that returns with another stack pointer: `DVDConvertPathToEntrynum` `0x80127CDC` and the `__savegpr`/`__restgpr` helpers at `0x80142934` / `0x80142958` are the callees on that path), or a write bypasses the watch (host-pointer copies). The same run with `memmove` and `memset` left unbound behaves identically, so those two replacements are not the cause.

Ruled out since: `memmove`/`memset` bindings, IPC delivery from `OSRestoreInterrupts` (`GCRECOMP_IPC_NOPOLL=1`), the DI destination (a clean MEM2 buffer, `0x13034060`), `r1` across `DVDConvertPathToEntrynum`. The first `Bad address` appears right after the first `/dev/di` read (the home-button archive), so the next experiment is to run with that read left out of the path (return a zero-filled buffer) and see whether the corruption follows the read or the code that handles its completion. `OSCreateThread` (`0x80122624`) is now named; `OSCreateThread`'s siblings (message queue, condition variable, alarm set) are still unnamed, so the scheduler HLE does not serve them.

Not tested: everything after `HBMInit`: video output, audio (the Wii AX microcode differs from the GameCube one `gcrecomp` emulates), input (no Wii Remote path yet), saves, THP movies, the other three releases.

## Next steps, in order

1. Find the first call that corrupts `r29` in `func_80087458` and the first read of an instruction word as a pointer (`[Memory] Bad address` now prints the guest call chain; the recompiler's `--trace` gives the call order): check the FST the SDK reads (`FstStart`), then every name bound by `symbols/rt4eaf.csv` that the runtime replaces (`hle_dump` lists the used replacements).
2. Name the thread, message, mutex and alarm functions the game uses that `identify` did not find (`OSCreateThread`, `OSInitMessageQueue`, ...), by hand with `strxref.py` / `sdaxref.py` evidence, so the scheduler HLE serves them.
3. `symbols/rt4eaf.extra_funcs.txt` from the unresolved calls of each run (`scripts/add-unresolved.sh`).
4. First frames: check the GP output against Dolphin, then the Wii AX audio.
5. Input: a `KPADRead` that fills `KPADStatus` from the keyboard and gamepads (the `KPADRead` address is not named yet), then rumble and the pointer.
6. NAND save data, THP movies, then the Europe and Japan builds (`scripts/port-symbols.py` of `tos-recomp` is the model for carrying the names over).

## Not tested

- Anything past `HBMInit` on the USA build. Other releases: code generated for none (only function discovery counts above).
- Differences between the USA, Europe and Japan builds beyond sizes and function counts.
- PS3: only the PKG header is read.
