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

Two defects found and fixed on the way (both in `gcrecomp`, branch `wii-mem2`):
- **SDK scheduler reached directly.** The Wii's DVD code calls `SelectThread` (`0x801223A8`) and `__OSReschedule` (`0x801225D0`); recompiled, they load a thread's registers from its `OSContext` (`OSLoadContext`) and replaced the running context (`r1` became `0x802210A8`, `r29` an instruction word: the source of the `Bad address` lines). Both are now replacements in `thread_funcs.cpp`.
- **Generator: `bctr` tail calls fell through.** The fallback of an unresolved `bctr` ran the indirect call and then continued into the code laid out after it; the allocator thunk `0x801AA328` (a tail call through the allocator's function table) was fused with the neighbouring thunk and looped for ever. The recompiler now emits `return;` after the switch. This changes the generated code of every game, GameCube ones included (the old output was wrong there too, but no regression run of `tos-recomp` was done).

A third generator defect explained the unlinked list: **a function whose tail jump reaches code below its own entry started executing in that borrowed block** (blocks are emitted in address order). The thunk `0x801AA328` ran the code of `0x801585B0` first. The recompiler now begins such functions with a `goto` to their entry.

Then, in order, each fixed with a small replacement or a name:
- the audio initialisation (`0x801371FC`, named `__AXInitDSPTask`) spins on a flag the Wii AX microcode would set; the Wii AX microcode is not emulated, so `src/main.cpp` sets the flag (silent audio for now);
- `GXWaitDrawDone` (`0x8013D3CC`): the Revolution SDK splits `GXDrawDone` into `GXSetDrawDone` and this; the GP has finished when the caller waits, so it uses the existing `GXDrawDone` replacement.

**State now: the USA build draws.** Headless run, 45 s, 60 frames saved, 56 of them non-black: the wrist-strap health-and-safety screen (`strapA_640x480_English.bin`, "Put on and tighten the wrist strap...") renders correctly on the GP's OpenGL backend (checked by eye on the last frame). `/dev/di` serves about 4.5 MB of game data after the home-button archive (files at partition offsets `0xB10EB1A0` to `0xB130C2E0`). The run is still loading when the watchdog stops it.

Input: `KPADRead` (`0x801725D4`, named) and `WPADProbe` now answer from the host pad (`gcrecomp/src/os/wpad_funcs.cpp`: D-pad, A, B, X to 1, Y to 2, Start to +, Z to -, L to Home; one 0xF0-byte `KPADStatus` per call, no pointer, no accelerometer). `KPADRead` is called about 5 000 times in 130 s. `TOSDNW_PRESS="0x100@20,0x100@23"` holds PAD bits for 300 ms at those seconds (through `g_pad_inject`, because the window layer rewrites `g_pad` each frame).

Where it waits now (guest threads sampled with gdb): the main thread sleeps in `DVDReadPrio` (`0x801285C4`), whose wait loop ends when the command block state (`[r27+0xC]`) becomes 0, -1 or 10 and whose wake-up is the read callback at `0x801286EC` (`OSWakeupThread(r13-0x7430)`); the last `/dev/di` read (`0x4F20` bytes at `0xB130C2E0`) was answered and its IPC interrupt taken, yet the state never reaches the end. The strap notice therefore cycles its two pages every 300 frames and the A presses do not advance it (a loading screen waiting for the load to finish, not for a button, as far as the code shows). The other guest threads wait in `OSReceiveMessage` / `OSSleepThread` (loader and audio threads).

Not tested: everything after the wrist-strap screen: the title screen, audio (the Wii AX microcode differs from the GameCube one `gcrecomp` emulates), input (no Wii Remote path yet), saves, THP movies, the other three releases.

## Next steps, in order

1. Why the DVD command block never reaches its end state after the last read: compare with the SDK's `stateBusy`/`cbForStateBusy` flow (`DVDLowRead` callback result semantics; the DI result is `1`), and check whether a second command is queued behind it. A regression run of `tos-recomp` against the three generator fixes (`bctr` tail call, entry block, scheduler replacements) is owed.
2. Name the thread, message, mutex and alarm functions the game uses that `identify` did not find (`OSCreateThread`, `OSInitMessageQueue`, ...), by hand with `strxref.py` / `sdaxref.py` evidence, so the scheduler HLE serves them.
3. `symbols/rt4eaf.extra_funcs.txt` from the unresolved calls of each run (`scripts/add-unresolved.sh`).
4. First frames: check the GP output against Dolphin, then the Wii AX audio.
5. Input: a `KPADRead` that fills `KPADStatus` from the keyboard and gamepads (the `KPADRead` address is not named yet), then rumble and the pointer.
6. NAND save data, THP movies, then the Europe and Japan builds (`scripts/port-symbols.py` of `tos-recomp` is the model for carrying the names over).

## Not tested

- Anything past `HBMInit` on the USA build. Other releases: code generated for none (only function discovery counts above).
- Differences between the USA, Europe and Japan builds beyond sizes and function counts.
- PS3: only the PKG header is read.
