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
- Wii Remote library HLE by name: `WUDInit`, `WPADInit`, `KPADInit` do nothing; `KPADRead` and `WPADProbe` answer from the host pad (see "Input").

Symbols (`symbols/rt4eaf.csv`, 297 names): `tools/sdk-identify` with Twilight Princess, Wind Waker (both PAL GameCube, decomp symbols) and the Tales of Symphonia French names as references (395 named, references agree on 152 of 155 shared addresses, layout pairings dropped), plus 12 hand names with their evidence in `symbols/rt4eaf.manual.csv`. `scripts/build-symbols.sh` merges them and removes the `DVD*` names: the GameCube runtime replaces those with host code that cannot serve a Wii (the SDK's DVD layer talks to `/dev/di`).

What the USA build does today (headless run, 30 s): `_start`, OS and exception tables, IPC to `/dev/stm/*`, `/dev/es` (title id, data directory), `SYSCONF` read through `/dev/fs`, `/dev/di` opened, GX initialised, the 14 interrupt handlers registered, the memory manager creates its five heaps (MEM1 18.7 MB, MEM2 3 + 18 + 30 + 3.8 MB) and allocates, the home-button-menu archive `HomeButton2/homeBtn_ENG.arc` is read from the disc through `/dev/di` at its FST offset.

Two defects found and fixed on the way (both in `gcrecomp`, branch `wii-mem2`):
- **SDK scheduler reached directly.** The Wii's DVD code calls `SelectThread` (`0x801223A8`) and `__OSReschedule` (`0x801225D0`); recompiled, they load a thread's registers from its `OSContext` (`OSLoadContext`) and replaced the running context (`r1` became `0x802210A8`, `r29` an instruction word: the source of the `Bad address` lines). Both are now replacements in `thread_funcs.cpp`.
- **Generator: `bctr` tail calls fell through.** The fallback of an unresolved `bctr` ran the indirect call and then continued into the code laid out after it; the allocator thunk `0x801AA328` (a tail call through the allocator's function table) was fused with the neighbouring thunk and looped for ever. The recompiler now emits `return;` after the switch. This changes the generated code of every game, GameCube ones included (the old output was wrong there too, but no regression run of `tos-recomp` was done).

A third generator defect explained the unlinked list: **a function whose tail jump reaches code below its own entry started executing in that borrowed block** (blocks are emitted in address order). The thunk `0x801AA328` ran the code of `0x801585B0` first. The recompiler now begins such functions with a `goto` to their entry.

Then, in order, each fixed with a small replacement or a name:
- the audio initialisation (`0x801371FC`, `__AXInitDSPTask`) spins on a flag the Wii AX microcode's first interrupt sets; it was bypassed in `src/main.cpp` until the Wii AX microcode was emulated (see "Wii AX audio" below; the bypass is gone);
- `GXWaitDrawDone` (`0x8013D3CC`): the Revolution SDK splits `GXDrawDone` into `GXSetDrawDone` and this; the GP has finished when the caller waits, so it uses the existing `GXDrawDone` replacement.

**The wrist-strap screen was a loading screen, and the DVD read never ended: three more generator and runtime defects.**
- **A `b` into another function copied its body.** `OSWakeupThread` was reached by the DVD read callback (`0x801286EC`: `b OSWakeupThread`); the generator laid the target out as blocks of the jumping function, so the native scheduler replacement of `OSWakeupThread` was never called and the sleeping main thread was never woken. An unconditional branch to the entry of another function is now a tail call (`CFG::split_tail_calls`, the emitter calls the target and returns). Every generated file changes, GameCube games too.
- **`OSSetAlarm` / `OSSetPeriodicAlarm` read their arguments from the wrong registers.** A 64-bit argument takes an odd-even register pair (EABI), so `tick` is `r5:r6` and the handler `r7` (periodic: start `r5:r6`, period `r7:r8`, handler `r9`); the replacement used `r4:r5` and `r6`, so the handler was a tick count. `OSSleepTicks` (suspend, alarm resumes) never returned. `0x801199C8` is named `OSSetAlarm`; `tests/test_threads.cpp` used the same wrong convention and is corrected. This affects `tos-recomp` too.
- **NAND skeleton.** The game measures the system directories (`ISFS_GetUsage` of `/meta`, `/ticket`, `/title/0001000x`, `/shared2/title`) and opens its title data directory; a missing one is a "Checking Wii system memory" failure with a Retry prompt. `register_default_devices` now creates a console's directories and the title's `data` directory.

**Locked cache and THP.** The opening movie (`Movie/op.thp`) is decoded by the SDK's THP code, which needs the locked cache (`HID2.LCE`, 16 KB at `0xE0000000`) and DMAs through `DMA_U` / `DMA_L` (SPR 922 / 923). `gcrecomp` now maps the scratchpad (`Memory`), and the recompiler emits `ppc_mfspr` / `ppc_mtspr` for SPR 920-923 (`src/runtime/spr.cpp`: HID2, WPAR, immediate DMA in 32-byte blocks). `OSReport` (`0x8011B5FC`) and `OSPanic` (`0x8011B68C`) are named, so the game's own assertion text reaches the log.

**Jump tables.** The recompiler's jump-table detection looked 24 instructions back for the `lis` that builds the base; a base hoisted to the prologue (a callee-saved register) was missed, and an unresolved `bctr` falls back to an indirect call to the case address, which is not a function (`Unresolved call to 0x80091878`, `0x8008D904`). Detection now follows the base register back through `lis` / `addi` / `ori` / `mr` (over the entry of the function and below it, up to the next function entry), tries the earlier definitions when the nearest leads to no code table, and finds the range check up to 64 instructions above. 305 tables resolved (286 before); 98 `bctr` remain unresolved, mostly tail calls through a function pointer, and 8 in one switch cluster at `0x800284BC`..`0x80028540` whose base is not a constant.

**State now: the USA and Europe builds reach the title screen, the opening movie plays.** Headless run on a fresh NAND, `TOSDNW_PRESS` pressing Start / A every 3 s from second 55: wrist-strap notices (2 pages, they cycle until the load ends), "Checking Wii system memory...", the Bandai Namco Games logo, the opening movie `Movie/op.thp` (colour, moving: 2 139 distinct frames in a 90 s run, up to the title-logo scene and beyond), and after the presses the title screen "Tales of Symphonia Dawn of the New World", "Press A and B.", checked by eye (EU: the same). The run keeps going at the title screen with no panic, no unresolved call and no bad address.

Three more defects fixed on the way to a correct picture and a moving movie:
- **TLUT source address.** `BP 0x65` (LOADTLUT1) took its source from the 21 low bits of `BP 0x64`; MEM2 lies above the 64 MB that reaches, so a palette in MEM2 was read from MEM1 (garbage palette: the speckled title logo). 24 bits now.
- **I4 / I8 alpha.** The decoder gave intensity textures an alpha of 255; hardware fills alpha with the intensity. THP builds the picture from I8 Y, U and V planes and subtracts the U and V alpha channels in TEV (`stage0: a = A0 - TEXA * K`), so the chroma was wrong (pink and green). `tests/efb_copy_test.cpp` encoded the old assumption and is corrected.
- **`AIInitDMA` was not named** (`0x80135084`), so the recompiled one wrote the AI registers while the replacements of `AIStartDMA` and the callback chain used their own state: the THP audio callback (`0x8009E204`, the AI DMA callback that feeds a 3-slot ring) never ran, the ring filled after 3 frames and the movie stopped. Named, the callback runs and the movie plays through.

Debugging aids added: the watchdog report lists the guest threads (state, sleep queue and call site, `r27`-`r29`); `GCRECOMP_THREAD_TRACE=1` logs `OSCreateThread` / `OSResumeThread` / `OSSuspendThread`; `GCRECOMP_SLEEP_TRACE=0xQUEUE` logs sleeps and wake-ups on one thread queue; `GCRECOMP_TRACE_ARGS` (already there) reads callbacks' arguments.

Input: `KPADRead` (`0x801725D4`, named) and `WPADProbe` (`0x801659C0`, named; the game's pad reader drops the sample when it does not return 0) answer from the host pad (`gcrecomp/src/os/wpad_funcs.cpp`: D-pad, A, B, X to 1, Y to 2, Start to +, Z to -, left stick to the Nunchuk stick, R to the Nunchuk Z button, L to its C button; no HOME key; one `KPADStatus` per call, no accelerometer; the pointer is the right stick, which moves a cursor that stays where it was left and is on screen while the stick moves, for 5 s after, and while Z is held). A **Nunchuk is attached**: after the movie the title shows "Press A and B" only once the stick is there, and with no Nunchuk it says "Please connect the Nunchuk to the Wii Remote." (`GCRECOMP_WII_EXTENSION=none` removes it). The title needs A and B **held together** for a moment (`press A+B hold=200` in a `TOS_SCRIPT`, see `scripts/input/title-menu.txt`); a press of A alone, or of both for a few frames, does nothing. `TOSDNW_PRESS="0x100@20,0x1000@23"` holds PAD bits (A `0x100`, Start `0x1000`) for 300 ms at those seconds (through `g_pad_inject`, because the window layer rewrites `g_pad` each frame).

Path past the title (USA, verified by screenshots): A+B held, the menu NEW GAME / LOAD / OPTIONS, A on NEW GAME, "Load clear data from Tales of Symphonia for the Nintendo GameCube to receive a reward?" (the default Yes loops on "There is no Memory Card in Slot A"; **No** with the D-pad then A goes on), the narrated intro and the first scene in Palmacosta (about 215 s into the run). Not tested: gameplay beyond that scene, load, options, how the movie's and the game's sound actually sounds (see "Wii AX audio"), saves, the other THP movies, Wii Remote pointer and motion (a Windows run: see "Windows"), a check of the GP output against Dolphin. `tos-recomp` has not been regenerated or run against the generator changes of this branch (tail-call split, jump tables, SPR hooks) nor the alarm fix.

## The other releases

`scripts/port-symbols.py` of `tos-recomp` carries the names from the USA build: 294 of 305 names for Europe (`symbols/rt4paf.csv`), 297 for the Japanese builds (`rt4jaf.csv` for rev 0, `rt4jaf1.csv` for rev 1; same game id, so the release id is passed to `scripts/regen.sh --game extracted/wii-jp0 --release rt4jaf`). The rejected ones are listed by the tool (`--report`). Code generated and built for all three.

- **Europe (RT4PAF):** boots like the USA build, same movie, same title screen.
- **Europe (RT4PAF):** the same as the USA build, rebuilt with the AI fix: the opening movie plays (1 675 distinct frames in a 90 s run) up to the title.
- **Japan (RT4JAF rev 0 and rev 1):** reaches the title screen (Japanese text drawn correctly) and plays the opening movie, headless and with `TOSDNW_PRESS`. Two things differed from the USA build. (1) The text of "Checking Wii system memory" is drawn with a Japanese font: `font1.bin` is a cabinet holding a 3.67 MB TPL, and the loader (`0x80081630`) allocates `0x3804E0` bytes from the last MEM2 heap (`0x93034000`..arena end: the three heaps before it are fixed at `0x32000`, `0x1200000` and `0x1E00000`, the last takes the rest of the arena, so its size depends on `OSGetMEM2ArenaHi`). With the old arena end `0x933E0000` that heap is 3.84 MB, the allocation failed, the loader stored NULL and the text drawer relocated address 0 (`Bad address` at `0x41460002`). `gcrecomp` now defaults the arena end to `0x93600000` (`hw::WII_MEM2_ARENA_DEFAULT_HI`, override `GCRECOMP_MEM2_ARENA_HI`); this value is inferred (enough for the 3.67 MB font plus what is already in the heap), not measured on a console. (2) The earlier hang in the IPC library (`0x800C2A78`, "freeDvdContext.inUse is true", a `b .` loop) was not a full ring: with the arena enlarged but the IOS heap still at `0x933E0000`, the font data overwrote the IPC request blocks there. The IOS heap now follows the arena end. `KPADRead`, `KPADInit` and `AIRegisterDMACallback` are named by hand in `rt4jaf.manual.csv` / `rt4jaf1.manual.csv` (addresses in the CSVs), so the host pad works there too.

## Wii AX audio

`DSPInit` (`0x801399DC` USA) is no longer named: its HLE only printed, so the SDK's `__DSPHandler` was never registered on interrupt 7 and the DSP task never ran. Unnamed, the SDK's own DSP code boots the emulated DSP ROM, uploads the game's microcode (crc `347112BA`, the Wii AX microcode) and receives its interrupts. `gcrecomp` (`src/audio/ax_hle.cpp`, `AxUcode` with `kCrcWii` / `kCrcWiiLater`) models that microcode: 3 ms frames (96 samples), command ids 0x00-0x0E (setup, process voice list, aux mix, compressor, output, Wiimote output, end), a parameter block without the updates section, voices read from main memory (MEM1/MEM2, no ARAM on a Wii), 29-bit physical addresses. The command ids and the parameter block layout were checked against the lists the game sends (`GCRECOMP_AX_TRACE=1`: 0 unknown commands over 18 000 lists). The Wiimote speaker buses are left silent. Other Wii microcode builds (other crcs) are not modelled.

Opening movie sound: the earlier "silent movie" was a wrong reading. The movie (`Movie/op.thp`) starts about 32 s into a run without input; before that the logos are silent. THP decodes its audio on the CPU and feeds the AI DMA from its own callback (`0x8009E204`), which chains the AX callback and mixes AX's block into the THP block (`0x8009DE20`); that works with the real DSP init. Checked against the movie's audio track decoded by ffmpeg (`gcrecomp/tools/audio-match.py`): the dump (`GCRECOMP_DUMP_AUDIO`) matches with normalised correlation 0.9999 at several points over 75 s, and so does a recording of the real SDL sink made with `gcrecomp/tools/audio-capture.sh`/`parec` (0.9998). About 5 % of the 1 s windows differ (movie seconds 17-24, and the first second): the capture is missing 100-300 samples there (dropped audio blocks); `AI` underruns stay 0. Cause not established (a guess: THP drops frames when the host is late). Dropped blocks (corrected): THP has no code that discards audio. What I first read as skipped samples (a positive shift) was the sign of the shift read the wrong way: every event of every run (quiet, loaded, SDL recording) is audio *inserted* late, silence of 40-400 samples at arbitrary sizes, not whole blocks. THP's mixer (`0x8009DE20`, called from the callback `0x8009E204`) takes samples from a 3-slot ring of decoded frames (about 1067 samples each; slots at `0x804E1450`.., producer index `+384`, consumer index `+388` of the player at `0x804E12F0`); when the current slot ends mid-block and the next one is empty, the rest of the block is the AX block alone, i.e. silence. The producer, `AudioDecode` (`0x8009ED44`, one frame per loop of the player at `0x8009F43C`), returned 0 every time (checked in a run, no 3 = "slot full"). A probe at the callback entry (temporary, not committed) showed the ring never below 350-600 buffered samples in a quiet run, so a drop needs the decoding thread to stall for about 11 ms or more. The VI model does not lose retraces here (0 missed of 5 943 in a loaded run), and `GCRECOMP_AI_BLOCKLOG=1` shows each THP block played once. Under 8-16 busy loops the movie lags and silence is inserted dozens of times (96.6 % of 0.1 s windows still match); in quiet runs the count was 5, 0, 0 and 0 (the recording of the real SDL sink: none). The only remedy found would be a faster or higher-priority emulator thread; I made no change. The one run with 5 events in a quiet run is not explained.

Title music: the title screen streams `Sound/stream/MUS_TOSM_S001.brstm` (seen in the disc reads), played by AX voices. Decoded by ffmpeg and compared with `tools/audio-match.py --from 50` against a USA dump: the 37 windows (1 s) inside the file all match at the first look (normalised correlation 1.0000 at the anchor); the 3 after it are past the end of the 42 s file (a loop). Least-squares gain 0.743 (the game's volume path), residual 31-49 dB below the signal at five points (the rest is not explained: a resampler or mixing difference, or other sounds). The same check on EU and JP rev 0 (same track, same result: 37 windows inside the file, 3 past its end). JP rev 1 and the other tracks were not checked; no sound effects.

Not verified: the Wiimote speaker, aux effects (reverb), the old Wii microcode builds, sequenced sounds beyond the menu effects, listening with ears (everything above compares the dump of what the game submits to the sink with the game's own files).

## Windows

`scripts/build-windows.sh` cross-compiles `tosdnw_boot.exe` with Zig (the pinned release of `tos-recomp`, SDL3 static) for all four releases; `scripts/windows-run.sh` runs a build on the Windows machine (Windows 11 Pro 10.0.26300, i7-6700K 4.0 GHz, GTX 980, no one signed in: the game window opens on the sign-in desktop through top-recomp's `win_console.ps1`) and fetches the log, the audio dump and screenshots; `scripts/verify-audio.sh --windows` and `scripts/verify-sfx.sh --windows` judge them with the same tools as on Linux.

Verified on that machine (OpenGL 3.3 through the NVIDIA driver, the real SDL3 audio sink open and draining: `[AI]` underruns 0, stalls 0):

- **Boot to the title, all four releases** (USA, EU, JP rev 0, JP rev 1), 150 s with the movie skipped by the script: 0 bad addresses, no stall; screenshots (USA only) of the title ("Press A and B", then NEW GAME / LOAD / OPTIONS and the "Load clear data" text) are as on Linux.
- **Title music**, `verify-audio.sh --windows`: 27 of 29 non-silent 1 s windows match `MUS_TOSM_S001.brstm` on every release (93.1 %; the other two are past the end of the 42 s file, the loop point), anchor correlation 1.0000. The same figure as Linux (final run of the same build: USA, EU, JP rev 0, JP rev 1).
- **Opening movie**, same script, against `Movie/op.thp`'s own sound track (windows of seconds 33-69): USA 35 of 35 and EU 35 of 35 (100 %); JP rev 0 26 of 32 (81 %) and JP rev 1 27 of 32 (84 %), with shifts of 2-32 ms at two or three points. Linux, same build: 100 % on all four. The Japanese movie is the weak spot on this machine (JP rev 0 81 %, JP rev 1 84 % here, with shifts of 2-32 ms at two or three points; Linux 100 %). Why, as far as I got (details under "The movie sound on this machine" below): each event is a stretch of 8-74 samples of silence inserted into the game's own mixed sound from the middle of one 3 ms block to its end, the sound going on after it, so the game had none ready when the AI callback asked; they come at the same seconds of the movie in different runs (37-41 s and 52-56 s), not in every run; the guest is 76-89 % busy then; not the disc (no read took 2 ms), not the renderer (`[sguard] stalls=0`), not a late idle wake (none over 4 ms), not a dropped picture (29.95 images/s), not the sink (`underruns 0`). Lowering the AI lead helped a little; it did not remove them.
- **Menu effects**, `verify-sfx.sh --windows`: the cursor effect `g0:rwsd0:w0` twice (0.97-0.98) and the confirm effect `g0:rwsd0:w1` (0.87-0.88) on every release (0.97-0.98, 0.98, 0.87-0.88). Linux, same build: the same three matches on all four (0.98, 0.98, 0.90).
- **New game to the field menu, USA** (`scripts/input/new-game-field-menu.txt`, 720 s, one run, made with the synchronous dump: the video, the log and the matches of the effects do not depend on the dump's timing, the sound's continuity might): the script's blind presses went through the intro and the first scene to Emil's room, then the field menu and its Equip submenu (screenshots `room`, `field-menu`, `field-equip`, the only ones taken in this run); 0 bad addresses; 241 076 AX frames for 240 926 AI blocks; the five effects of the field menu found in the dump at their times: confirm `w1` 0.84 and 0.78, cursor `w0` 0.93, cancel `w2` 0.82 and 0.77. JP rev 0, same script and length: Emil's room and the field menu in Japanese (screenshots `room`, `field-menu`, `field-equip`; the Equip submenu is not open in the last one), 0 bad addresses, 0 stalls, 241 020 AX frames for 240 946 AI blocks. The brsar check was not run on that dump.

What Windows showed that Linux did not, all in `gcrecomp`:

- **The audio dump disturbed the sound it recorded.** `GCRECOMP_DUMP_AUDIO` wrote the file from the guest thread at every 3 ms block (a seek, the data, a seek, the header, a flush). On this machine (Defender's real-time protection on) the movie sound then matched its track in 25-66 % of the 1 s windows in about 40 runs, in a third of them not even the loudest window matched; I spent most of a day on the guest's speed, compile flags, a recompiler change that keeps the registers in locals (verified frame for frame, 10 % faster, dropped), thread priority, affinity, the timer resolution and the CPU clock before a print at every block, which made the sound right, pointed at the file I/O. The dump is now written by a thread of its own: 89 %, 97 % and 100 % in the next three runs, 100 % in the final run. The mechanism (the flushes or a file system filter) is not pinned down; `gcrecomp/docs/DEBUGGING.md`, "Audio", lists what had no effect. The title music, movie and menu-effect figures above were measured with the new dump; the field-menu runs below (USA and JP rev 0) were made with the old one. Measurements of the game's sound made with the old dump on Windows say nothing about the game.
- **AX frames skipped after a stall.** When the guest thread stalls, one poll starts several 3 ms AI blocks at once; the SDK starts an AX frame from the AI callback only when the previous frame's DSP interrupt was handled, and that interrupt was delivered once after the poll: 25 157 AX frames ran in 125 s instead of about 41 700 (with the synchronous dump). The DSP interrupt is now delivered after each AI callback (`src/os/ai_funcs.cpp`): 41 540 frames for 41 724 blocks. A stall that the dump caused is the only one seen; whether the game stalls this way without it was not measured.
- **Timer resolution.** `timeBeginPeriod(1)` is ignored by Windows 11 for a process whose window is minimised or hidden (a 1 ms sleep took 15.8 ms in `gcrecomp/tools/win_timer_probe.cpp`); the process now opts out (`PROCESS_POWER_THROTTLING_IGNORE_TIMER_RESOLUTION`). Measured with the probe only, not in the game with a minimised window.

What the machine's speed is, for the record: the guest thread is busy 76-90 % of the time during the movie (the SDK decodes the pictures on the CPU; `idle=` of `GCRECOMP_BENCH`), against about 60 % on the Ryzen under load. It keeps up: 30 images/s, no late audio once the dump is out of the way.

### The movie sound on this machine

The Japanese opening movie (and only it: USA and EU matched in every run) loses a few hundred microseconds of sound in two or three places on the Windows i7-6700K. Measured with `tools/audio-match.py` (the shifts it reports are 1 to 74 samples) and then sample by sample on one loss of a Windows run (34 samples at 41.95 s, with the old 60 ms lead): the capture holds 34 zero samples between two stretches that match the movie's own track, the later stretch matches the track shifted by exactly 34 samples, and the zeros start 62 samples into a 96-sample block and end with it. The other losses are the same size class; I did not open them. That is what the game's THP mixer would write if its queue of decoded sound had nothing for the rest of the block: in the lifted code of the function at 0x8009D0E4 (JP rev 0) the mixer keeps a small ring of buffers (the index follows three 12-byte entries), each with a count of valid samples, and passes the block through when the current one has none. Read from the code, not tested; I did not look at what fills the ring.

What I tried, on 3 to 10 runs each (a run is 1.7 minutes; 1 s windows of the movie that match the track, 36 s): the AI lead at 60 ms (the old default), 30, 20, 35, and now 15 ms with 45 ms of silence queued in the sink (`GCRECOMP_AI_LEAD_MS`, `GCRECOMP_AI_PRIME_MS`). With the old 60 ms none of about 6 runs was clean (78-91 %); with the new defaults 5 of 14 JP runs were (97 %, one first-window mismatch that every run has: the movie's first second), the rest 78-94 %; USA and EU were at 100 % in every run. So the lead matters little or not, and the rest comes from the guest being late by a few milliseconds at the heaviest moments of the movie. What did not show: disc reads (`GCRECOMP_DI_SLOW_MS=2`: none in 6 runs), the renderer (`[sguard] stalls=0`), late idle wakes (`GCRECOMP_LATE_TRACE=4`: none), dropped pictures, sink underruns (0). Not tried: making the guest faster (30 `gdb` samples of a Linux run put the time in the picture decoder, `func_8015A008` to `func_8015C62C` in JP rev 1, with the memory accessors' guard slow path in 5 of the 35 top frames), which is what a margin of a few milliseconds would need. On Linux with a quiet host (load 2 to 6) the movie matched 100 % on all four releases and in 6 of 6 JP rev 0 runs at both 30 and 60 ms.

Not tested on Windows: listening, a minimised window during play, a gamepad, vsync and the overlay, a second Windows machine, any part of the game other than the title, the opening movie, the field menu and the fights (the bear, Marta's, Richter's tutorial fight).

## Next steps, in order

1. New game and the first field map; compare the picture with Dolphin.
2. (done) The Japanese builds reach the title.
3. Name the thread, message, mutex and alarm functions the game uses that `identify` did not find (`OSCreateThread`, `OSInitMessageQueue`, ...), by hand with `strxref.py` / `sdaxref.py` evidence, so the scheduler HLE serves them.
4. Regenerate and run `tos-recomp` against this branch of `gcrecomp` (tail-call split, jump tables, SPR hooks, alarm fix).
5. NAND save data; the Wii Remote pointer and motion.
6. Listen to the game's own sound (BRSAR streams) and compare it with Dolphin.

## Not tested

- Chapter 1 past the moss switch in the Sinoa cave: on USA Linux, by hand, Emil got the Sorcerer's Ring after *Seeing is Believing*, aimed it with the right stick (the Wii Remote's pointer), fired, pressed the switch it revealed and the door opened; the next fight (the Imp of the walkthroughs) was not reached, the drive by screenshots lost its way in the cave; past `VE01_004` on any release but USA Linux; the audio of everything after the tutorial fight, and  combat other than the bear, Marta's fight and the tutorial one; the EU chapter by a tape (it was played by hand).
- Differences between the USA, Europe and Japan builds beyond sizes and function counts.
- PS3: only the PKG header is read.

Audio under host load (measured): the AI DMA is now advanced by a scheduler timer (longest poll gap 17-23 ms before, at most 3.8 ms after), with the lead unchanged at 60 ms at the time (24 ms was tried; in loaded runs 8 ms was worse, 60 ms no worse; the default is now a 15 ms lead plus 45 ms of silence in the sink, see "The movie sound on this machine"). Neither removed the silent gaps in the movie sound when the host is busy: runs with four busy loops gave 56 gap events before and 48, 19 and 14 after, and the same load with the lead at 8 ms or 60 ms gave 22 and 32, 9 and 3 (one run in that series hung at boot, see below). The run-to-run spread is larger than any effect; idle wakes were at most 5.6 ms late, the renderer wait exceeded 4 ms twice in 120 s. I could not tie the gaps to one cause; they appear only when the host is loaded (the quiet-run events had a load average of 10 from other jobs). Not fixed.

Boot hang found on the way: with the real DSP init, the 256K-memory-operation poll could deliver the DSP interrupt inside `reschedule()`, which holds the scheduler lock; the handler's `OSSendMessage` then locked it again (about 1 boot in 10 under load, a deadlock in `put_message`). `sched::interrupts_enabled()` is now false inside a scheduler call.

EU boot failure (`Bad address: 0x52543450` from `func_8019C2D4`, or a hang before the SND init): found and fixed. The poll every 256K memory operations delivered the AI and DSP interrupts on `g_ctx`, the main thread's context, whatever guest thread ran; the handler's scheduler calls then recorded that context as the running thread's, and the next interrupt used the main thread's registers as the "interrupted" ones. It is now `sched::current_context()`. Before the fix, 5 of 5 EU boots under four busy loops (with `GCRECOMP_AX_TRACE` and the audio dump) failed within the first 12 runs; after it 40 of 40 EU, 15 of 15 JP rev 0 and 15 of 15 USA boots were clean. I did not identify which guest read the null pointer (the trace of the faulting thread was never obtained), so the link between the aliasing and that fault is the before/after count, not a traced cause. JP rev 1 was not run in this series.

Second lock deadlock, found with a 150 s USA run under load: `~Op` decremented the busy counter before `sync_all()` wrote guest memory under the scheduler lock, so the 256K-operation poll delivered the DSP interrupt there and its `OSSendMessage` locked again (gdb: `os_lock_mutex` -> `sync_all` -> `dsp_poll` -> handler -> `put_message`). `sync_all` and `exit_current` now count as busy. 12 of 12 USA runs of 150 s under four busy loops were clean afterwards (the run before the fix stalled in the first 3).

Title music, four releases, after these fixes (Start pressed at 70 s and 75 s, 150 s run, audio dump compared with `MUS_TOSM_S001.brstm` for 85-115 s, load average 7-10 from other jobs): every window inside the file matches in EU, JP rev 0 and JP rev 1 (27 of 29, the other two are past the end of the 42 s file); USA 26 of 29 (one 6 ms event at 103 s). JP rev 0 had matched nothing before: the scheduler's AI tick raised the AI interrupt without the DSP interrupt that the poll points deliver right after it, and the AX library then dropped frames (shifts of whole 3 ms blocks). The tick now delivers the pending DSP interrupt too (`dsp_deliver_pending`).

Not found: which guest read the null pointer of the EU failure. After the context fix it no longer occurs, so it cannot be traced.

Sound effect check (`scripts/verify-sfx.sh`, `gcrecomp/tools/brsar-match.py`): the title music uses two AX voices, and the first effect appears when A is pressed in the title menu (pressed at 78 s): a third voice, ADPCM from MEM2, not looped, about 0.57 s. The tool decodes the 690 mono waves of the sound archive itself and slides them over the capture: the best match is `g0:rwsd0:w1` (0.57 s) at 78.2 s in USA, EU, JP rev 0 and JP rev 1, normalised correlation 0.89 (0.890, 0.894, 0.890, 0.891) with the music playing over it, least-squares gain 0.526 in all four. The next best wave scores below 0.5. This confirms the sample data, the ADPCM decoding, the start time and that exactly this wave plays. It does not check the amplitude and pan (the gain 0.526 has no reference: I did not compare with another emulator), the effects of other scenes, pitch-shifted voices (the matcher does not find those), the 11 stereo waves, or sequenced music (RSEQ). The title menu played only this one effect in 170 s of presses, so most of the 690 waves were never exercised.

More effects (`scripts/verify-sfx.sh`, `scripts/input/title-menu.txt`): the title menu's cursor movement is `g0:rwsd0:w0` (0.17 s, one voice, no pitch change): correlation 0.97-0.98 at 111.07 s and 115.07 s (D at 111 s, U at 115 s) on USA, EU, JP rev 0 and JP rev 1, gain 0.52-0.53, the same gain as the confirm effect (`w1`, 0.86-0.89 at 119.08 s). The three checks pass on the four releases with a load average of 16-23 on the host. A cursor move inside the Yes/No dialog scored 0.73 with gain 0.38 (one run, USA): not explained (volume of that menu, or another sound over it). The other presses of the flow (the dialog text, the narration, the first scene) matched no wave of the archive above 0.62, the narration and the music being streams (`Sound/stream`), not archive waves; I have not looked for them in the stream files.

### Playing past the first scene (USA, headless runs with `TOS_SCRIPT`)

`scripts/input/new-game-field-menu.txt` replays the flow below. Everything here was seen on screenshots of the USA build, with a host load average of about 20; no run had a bad address or a stall.

- After the first scene (Palmacosta, then the burning town, Emil and the girl) the game goes on by itself: the night scene with Emil and Lloyd's victim, then Emil's bedroom in Luin, at about 633 s into the run with A pressed every 10 s. The bedroom is playable: the left stick walks Emil (the camera and the animation follow), A talks or uses a door (an "Exit" prompt shows at the right door).
- + opens the field menu (Artes, Equip, Item, Strategy, Status, Library, System; Location Luin, Chapter 1 World in Discord, play time, Gald 100); D moves the cursor, A opens Equip (Equipment, Skill), B goes back. The menu draws correctly (portrait, HP/TP bars, the button hints).
- The right door of the bedroom starts the scene with Flora (Emil's aunt), which sends Emil back; the way on is the south exit of Flora's room (the walkthroughs say "exit to the south and down the stairs"), which opens the outdoor view of Luin (the house with the "Enter" prompt on its door).
- Scripting traps: `stick` does not block, so two `stick` commands in a row make the second replace the first (use `wait N` between them); wall-clock waits drift with the host load, so presses made at the door sometimes miss the trigger (about half of my six runs did not get through); pressing A at the house door goes back in.
- **Not reached in these runs:** a battle, saves, the world map: see "The first fight" below, reached later by a live run.

Field menu effects (`scripts/input/new-game-field-menu.txt`, USA, `brsar-match.py` on the dump, windows of 2 s after each press): opening the menu with + and A in the Equip submenu are the confirm effect `g0:rwsd0:w1` (0.85 at 647.6 s, 0.78 at 655.6 s, gain 0.53), D is the cursor effect `g0:rwsd0:w0` (0.94 at 651.6 s, gain 0.53), and B is a third effect, `g0:rwsd0:w2` (0.43 s, cancel: 0.82 at 659.6 s and 0.77 at 663.6 s, gain 0.48). Walking in the room, the Z, 1 and 2 buttons: no wave of the archive scores above 0.4 (footsteps are probably not in this archive, or are streamed; not looked at). `verify-sfx.sh` does not run this long flow; the cancel effect is the one new wave. One release only (USA).

### Luin, as far as I got (USA, a live run driven with `TOS_SCRIPT_FOLLOW`; no battle)

What was seen on screenshots after the bedroom: the door of the bedroom (stand in front of it: right, then a little down, then right; "Exit" shows), Flora's scene, the south exit of her room (walk right along the carpet, then down past the chest: "A Exit"), the outdoor view of the house and its stairs, the howl scene at the bottom of the stairs ("There's that howl again. It sounds like it's coming from the fountain plaza."), the mountain road to the **fountain plaza** (the statue of Lloyd), and the scene there with the two thugs ("I swear allegiance to Lloyd the Great", reached by pressing A through the choice, which takes the first answer; the walkthroughs say to refuse). After it Emil is free in the plaza. The town draws, scrolls and changes camera at the screen edges with no error; the NPCs walk; the sound and the text are fine.

(Settled later, see "The first fight": Richter only appears in the plaza once the fountain scene is over, and talking to him works.) What did not work at the time: the walkthroughs say to go down the "southwest bridge" of the central screen and talk to the stranger who helped Emil. I found a tall man with long red-brown hair at the angel statue of the plaza below, a seated man on a wooden landing south of it, a "Former Ship Owner" at the end of the walkway east of the bridge, and none of them answered (the ship owner only repeats his lines; the "Talk" prompt appeared next to the seated man, but A did nothing). I do not know if this is the game waiting for the refusal branch, a trigger I did not hit, or a bug of the port (input or event flag). **Not established.** Everything after that (Richter, the scenes at the town exits, Lake Sinoa Cave, the first battles) was not reached, so no battle sound was checked.

Tools used for this (gcrecomp): `TOS_SCRIPT_FOLLOW=file` (the run reads commands appended to the file, so each step can be decided from the last screenshot), `speed F` / `GCRECOMP_SPEED` (the frame-driven parts go F times faster; the cutscenes follow the clock and do not), and frame waits. Controls are relative to the fixed camera of each screen, so walking is by trial and error with a screenshot per move.

### Making the guest faster for the Japanese movie

Where the guest spends its time in the movie, from `gdb` samples of the Linux JP rev 1 run (40 samples of the stack, then the addresses of the slow paths): in `Memory::guard_read_slow` in 9 of 40, and every out-of-line store (42 578 in 15 s) was to 0xE000xxxx. Two causes, both in the runtime, not in the game:

- The read guard's page bitmap covered the first 128 MB of the host span, and the Wii's MEM2 (where the decoded pictures live) starts at 256 MB of it: while any copy was pending, every read of MEM2 took the spin lock and the range loop. The bitmap now maps MEM1 below 64 MB and MEM2's first 64 MB (`Memory::guard_page`).
- The locked cache (the SDK's picture decoder works in its 16 KB at 0xE0000000) went through the whole general slow path for every byte; the slow accessors now test for it first and the buffer is a member of `Memory` (`gcrecomp/tests/memory_mem2_test.cpp` covers both).

Measured on the Linux JP rev 1 build, mean idle share of the guest thread over seconds 40-62 of the film (`GCRECOMP_BENCH`, three runs of the old and the new build alternating, host load 5 to 7): old 52 to 64 %, new 66 to 72 %; on a quiet Windows i7-6700K, 31 to 36 % idle against 11 to 25 % before. `-DGCRECOMP_FORCE_INLINE_MEMORY` (every access inlined, three times the compile time, a binary of 87 MB against 25 MB) was measured too and gave nothing here (60 to 63 % against 61 to 66 %), so it is not on.

The Windows machine is shared: other jobs compile (six `clang++` at 70 %) and run games (a game at 300 %) on it. A run made then is no measure: a film at 20 images/s and the sound 1.5 times too slow (no window matched). `scripts/windows-run.sh` now waits for the machine to be quiet (`--wait-quiet`, total CPU under 30 % twice in a row, up to 30 minutes, `noisy.txt` when it went on anyway). Film runs of JP rev 1 after the change, before the machine got busy again (guest idle 31 to 36 %, 22 % in the last): 3.1 % (the first, made right after the exe was sent; not looked into, and the machine's load then was not measured), 96.9, 96.9 and 90.6 %. The next runs, made while other jobs were running, are not counted (20 images/s, no match at all, or 9 to 38 %). Then, with `--wait-quiet`, on the Windows machine when it was quiet (guest idle 44 to 45 %): JP rev 1 4 runs of 4 and JP rev 0 3 runs of 3 at 96.9 % (31 of 32 windows), no shift of the sound track in any of them (the gaps of 2 to 32 ms are gone). The one window that does not match is the same in every Windows run, 36.00 s, the first second of the movie, where the capture and the file are not yet aligned (its correlation reads 0.16; Linux reads 32 of 32 there); USA and EU read 35 of 35 on Windows, which is the same movie without that edge. The title music and the menu effects were not run again on Windows after the change.

### The first fight (USA)

Reached by a live run (`TOS_SCRIPT_FOLLOW`, `speed 4` for the cutscenes, a screenshot per step): Emil's room, Flora, the street, the long bridge, the plaza, the bridge north to the fountain (the two thugs; the choice takes the first answer, the scene goes on the same way), the plaza again where Richter stands below the statue (A talks to him), the street and the east bridge (the Town Watchman scene), the inn, whose green lotus is the save point: standing on it, A, A opens the save menu; slot 01 was saved (2:35 of play time) and then LOADed from the title. From the saved game: out of the inn, east to the bridge ("A To Field"), the world map (+ list: Lake Sinoa Cave, new), Go, a scene, and the fight with the bear in the dry lake: Emil alone ("Guard Break", the guard bubble, HP going down), a scene in which Marta arrives, then the fight with both ("2 Hits 61 Damage", a combo, a finishing blow), then a flashback scene. `scripts/input/load-to-battle.txt` replays the part from the title; `scripts/verify-battle.sh` runs it and checks the audio.

Facts found on the way: the script engine's `wait-file` could not see a Wii game's file opens (its SDK reads the FST itself), so `/dev/di` now reports the file a read starts in (`[script] frame N: game opened PATH`), which gave the fight's timeline: the bear `BATTLE/ENEMY/bst103.bin` and Emil `BATTLE/CHARACTER/emi02.bin` at frame 11795, the battle theme `MUS_TOSM_B006.brstm` at 11854, the voice streams `VB10_0301.brstm`, the scene after the fight at 14864. The same hold of the stick walks about four times as far at speed 4 as at speed 1, so the walking in the script is for speed 1. The harness wrote every presented frame (3 to 4 MB) when `TOSDNW_SCREENSHOT_DIR` was set without `TOSDNW_MAX_SHOTS`: one of my runs wrote 384 GB of them and filled the disk (for a few minutes for every job of the machine) before I noticed; `tosdnw_boot` now writes only the script's `shot`s unless `TOSDNW_MAX_SHOTS=N` asks for frames.

Audio of the fight (`verify-battle.sh`; the dump's clock is the VI retrace, the battle theme opens at frame 11854 and plays from 197.77 s of the dump):

| | Linux (Ryzen, load 3-4) | Windows (i7-6700K) |
| --- | --- | --- |
| run clean (bad addresses, stalls) | 0, 0 | 0, 0 |
| the battle theme `MUS_TOSM_B006.brstm`: window matching the file sample for sample (corr.) | 1.0000 | 0.9988 |
| windows of the fight at the same place in the file with the effects over them (corr. >= 0.4) | 37 of 37 | 37 of 37 |
| `g13:rwsd0:w2` (1.06 s) | 0.79 (gain 0.64) | 0.82 (0.66) |
| `g13:rwsd0:w1` (0.78 s) | 0.77 (0.65) | 0.79 (0.66) |
| `g13:rwsd0:w3` (0.70 s) | 0.69 (0.57) | 0.72 (0.62) |
| `g13:rwsd0:w0` (0.48 s) | 0.66 (0.61) | 0.69 (0.65) |

### The first fight on the European and Japanese releases

A save is for its release: the USA save was listed by the European game ("2:35, World in Discord, Luin") and then refused as corrupt when chosen; the files differ in size (USA 207 616 bytes, EU 207 648, JP 203 904) and their two words of header are plain sums of the 32-bit words (the second over everything after it). I played to the inn of Luin and saved on the European release and on Japanese rev 0 the same way (`scripts/input/load-to-battle.txt` says how); the Japanese rev 0 save loads in rev 1. The same script then gets the fight on all four releases. The European game runs at 50 Hz (the dump's clock is the frame counter / 50: its battle theme opens at frame 9927 and starts at 198.55 s), which `verify-battle.sh` now knows.

| release, run | fight reached | battle theme (windows matching) | `g13:rwsd0` waves found with a score >= 0.55 (the Japanese ones are longer and overlap more: 0.55 to 0.75) |
| --- | --- | --- | --- |
| USA, Linux | yes (frame 11794) | 37 of 37 | 4 of 4 (0.66-0.79) |
| USA, Windows | yes | 37 of 37 | 4 of 4 (0.69-0.82) |
| EU, Linux | yes (frame 9877) | 37 of 37 | 4 of 4 (0.66-0.77) |
| EU, Windows (machine at 47 % from other jobs) | yes (9920) | 37 of 37 | 4 of 4 (0.69-0.79) |
| JP rev 0, Linux | yes (11790) | 37 of 37 | 3 of 4 (0.60-0.76) |
| JP rev 1, Linux | yes (11789) | 37 of 37 | 4 of 4 (0.56-0.70) |
| JP rev 0, Windows, run 1 (machine busy) | yes (11819) | 37 of 37 | 1 of 4 (w2 0.72): fails |
| JP rev 0, Windows, run 2 | yes (11812) | 37 of 37 | 4 of 4 (0.55-0.70) |
| JP rev 1, Windows, run 1 (machine busy) | yes (11806) | 37 of 37 | 4 of 4 (0.55-0.76) |
| JP rev 1, Windows, run 2 | yes (11814) | 37 of 37 | 3 of 4 (0.58-0.74) |

### The second fight (Marta joins)

The same run goes on (A is pressed until the victory theme opens, the run lasts 560 s): the scene with Marta, then the second fight, which the game starts by opening `BATTLE/CHARACTER/mar.bin` (frame about 20 030 at 60 Hz, 16 760 at 50 Hz, i.e. 335 s after the start on every release) and the theme `MUS_TOSM_B007.brstm`. `verify-battle.sh` checks it as the first: the theme in the dump (at least 80 % of the 1 s windows at 0.4 or more against the file; the first fight needs 90 %) and at least three of the four `g13:rwsd0` waves at 0.55 or more in the 38 s after the start.

| release, run | second theme (windows matching) | waves |
| --- | --- | --- |
| USA, Linux | 33 of 37 (89 %) | 4 of 4 (0.74-0.82) |
| EU, Linux | 37 of 37 | 4 of 4 (0.73-0.82) |
| JP rev 0, Linux | 37 of 37 | 3 of 4 (0.63-0.67) |
| JP rev 1, Linux | 34 of 37 (92 %) | 3 of 4 (0.57-0.75) |
| USA, Windows | 32 of 37 (86 %) | 4 of 4 (0.63-0.83) |
| EU, Windows | 31 of 37 (84 %); a second run 37 of 37 | 3 of 4 (0.67-0.84); second run 4 of 4 |
| JP rev 0, Windows | 33 of 37 (89 %) | 4 of 4 (0.60-0.76) |
| JP rev 1, Windows | 37 of 37 | 4 of 4 (0.60-0.76) |

The windows below 0.4 read 0.31 to 0.39, one second each and never in a row, with no shift of the track in the one run I looked at for it (EU, Windows: `audio-match` prints a shift line for a gap, there was none); they are where effects and voices are loud over the music (the voice streams `VB09_*` open near some of them). I did not show that. The thresholds for this check (80 %, not the 90 % of the first fight) were set after seeing these figures: a wrong or absent theme reads about 0 %, which is what the check is for. Not watched: the scene's voices against their streams.

Earlier runs of the same flow (with other builds of the AI lead): Linux 3 times and Windows once, the same four waves at 0.66-0.80, plus `g0:rwsd1:w120` (0.16 s, 0.66) in two. The four waves of group 13 are the sounds of the fight that AX plays at their own pitch; the correlation is below the menu effects' (0.98) because the music and the other sounds play over them, and every wave comes with the same gain in both runs and on both machines. Limits: one fight; the effects AX plays resampled (the sword swings and hits, as far as can be told: `brsar-match` does not find pitch-shifted waves) are not checked; the volume and pan of a voice have no reference; the voices of the scenes are streams (`VS01_014_*.brstm`), which I did not compare; no listening, no comparison with Dolphin; one Windows machine.

### How the second fight ends, and the lakebed

Read from the files the game opened (`verify-battle.sh` checks the order), on the four releases, Linux and Windows: the fight ends with the victory theme `MUS_TOSM_B004.brstm` (opened 69 to 96 s of the game's clock after Marta's model), the scene `Map/ep01_sc014` plays again (the voices `VS01_014_014` to `_018`, the track `RTS_EP01_SC14_D`), and the game opens `Map/d21_01.bin`, Lake Sinoa's lakebed, with the field theme `MUS_TOSM_D007`. The script runs at `speed 4` from the victory on (the dump after it is not judged). Each of the eight runs (USA, EU, JP rev 0, JP rev 1; Linux and Windows) passed that check (the EU and JP rev 1 Linux runs were made before the effect windows were lengthened, so they were judged on the 38 s ones; the others on the new ones): no bad address, no stall, and the second theme at 81 to 100 % of the windows (USA Linux 30 of 37, the lowest, with the 80 % threshold of the first check; EU Linux 31 of 37).

The first fight's effect window is now taken until the fight is over (the scene after it) instead of 38 s: the cries come at the player's blows, so how many play in 38 s varies from run to run (JP rev 0, Linux: 4 of 4, then 2 of 4 in the next run; with the longer window 3 of 4). The second fight's, until the victory theme.

Played by hand on the USA release after the fight (a live run, a screenshot per step, USA Linux only): the lakebed on foot (Emil alone, the cave's mouth is a walk up the dirt slope on the right; the watchman at it says "Stop right there! Turn around and go home, now!"), the skit button (the Nunchuk C button: `press trigger-l`) opens "Strange Girl" with voices ("I wonder if that guy is still in town ... Marta"), on the way back the scene with Alba and the watchmen (`VS01_015_*`), "A To Field" and the world map back to Luin, the menu's Journal ("I decided to go back into town to find the man I saw before"), the church (`Map/t11_i03`). The man is Richter; he is upstairs in the shop left of the church (see below).

### Richter, the cave's first scenes and its tutorial fight (USA live, replayed on Japanese rev 0)

Found with the GameFAQs walkthroughs (HolyLancer9, WishingTikal) once the lakebed was done: back in Luin the man is not where he was, he is **upstairs in the shop left of the church** (the arched porch at the plaza's top right is the shop, `Map/t11_i04`; its stairs, at the back right, lead to `Map/t11_i05`). Walking up to him starts his scene (`VS01_016_001` to `_020`); outside, a second one (`VS01_017_001` to `_007`) in which he joins; then the cave (the world map's location list: U or D picks Luin or Lake Sinoa Cave, A, A), where the guards' scene (`VS01_018_001` to `_029`) ends with Richter brushing them aside and the cave's door opening. Past it: the scene `VE01_001`, the tutorial fight with Richter in the party (a Polwigle; its tutorial boxes need A; Richter's `VB16_*` voices play, the arts Mortal Summer, Mortal Spring and Aqua Edge ran), `VE01_002_001` to `_016`, the results screen, `VE01_003` and `VE01_004` (to `_019`, "Emil! Stop!"), with the cave's save point and Marta's door still ahead. I looked at screenshots all along (USA): the fight, the boxes and the scenes were as the game shows them.

`scripts/input/chapter1-richter.txt` is the recording of that USA run (waits in wall seconds, idle gaps capped; my dead ends stay in it) and `scripts/verify-story.sh` runs it and checks the order of the story files the game opened (16 files, `Map/d21_01.bin` to `VE01_004_019`), a clean log and no stall. About 70 minutes (80 with `--audio`).

| release | result |
| --- | --- |
| USA, Linux | the run it was recorded from; replayed once by `verify-story.sh --audio`: all 16 files in order (`VE01_004_019` at frame 194 922), no bad address, no stall |
| JP rev 0, Linux | replayed twice, the second time by `verify-story.sh --audio` itself: all 16 files in order (`VE01_004_019` at frame 193 492), no bad address, no stall |
| JP rev 1, Linux | `verify-story.sh --audio` once failed after `VE01_003_014`: the fight ended later and the recorded walk down the cave was lost in its dialogue (Emil stands in the corridor to the end). The tape now waits for `VE01_002_016` and `VE01_003_014` before those two walks: all 16 files in order (`VE01_004_019` at frame 204 036), and the same on JP rev 0 (202 467) and USA (200 336), no bad address, no stall. One run per release with this tape |
| EU, Linux | not by the tape (below); played by hand with a screenshot per step: all of it, to `VE01_004_019` |
| Windows | the long tape does not hold: USA stayed downstairs in the shop, JP rev 0 wandered in Luin's streets (one run each). The fight is checked there by the short route below |

#### The European release, by hand

The tape does not reproduce on EU: it reaches the lakebed, Alba's scene (`VS01_015`) and Luin's plaza, then never reaches the shop. The recording carries every detour of mine and the same commands land elsewhere on the other release; I did not find which of the differences (the plaza characters' movement, the 50 Hz clock) matters. So the chapter was played on EU as the USA one was: a live run (`TOS_SCRIPT_FOLLOW`, a screenshot after every few commands), starting from the EU save at Luin's inn. First opens of the log (EU, frames of the 50 Hz retrace):

| | frame | | frame |
| --- | --- | --- | --- |
| lakebed `Map/d21_01.bin` | 44 075 | the guards `VS01_018_001` / `_029` | 193 360 / 199 252 |
| Alba `VS01_015_001` | 79 854 | `VE01_001_001` (the door open) | 210 795 |
| the shop upstairs `Map/t11_i05.bin` | 89 855 | Richter's model, battle theme `MUS_TOSM_B016` | 212 313, 212 366 |
| Richter `VS01_016_001` / `_020` | 96 655 / 99 428 | victory theme `MUS_TOSM_B004` | 228 064 |
| he joins `VS01_017_001` / `_007` | 158 965 / 159 648 | `VE01_003_001`, `VE01_004_001` / `_019` | 232 084, 235 878 / 238 561 |

What the route needed that the notes above do not say (found on EU, probably the same on the others):

- At the cave's mouth the scene ends by itself; a mashed A goes on talking to the watchman, so stop pressing when the dialogue is gone. The road back down passes behind a hill (Emil is hidden by it for a few seconds, the camera does not follow him); a rock at the road's foot stops `down`, `left` goes round it.
- The world map's location list is reopened on Luin each time: D-pad U opens it and moves the cursor, the title bar lags one input behind, A then A (Go).
- Upstairs in the shop the stairs down are not where the stairs up arrive: after Richter's scene Emil stands in the corridor between the shopkeeper and the armchair; the way down is a push to the right and slightly down (`stick 100 -60 hold=25`; the eight directions from that spot, tried one after the other, found only this one). The shop's door is at the bottom left (`A Exit`).
- The tutorial fight ended with A alone, in about 15 000 frames (a Polwigle, `BATTLE/ENEMY/aqu400.bin`): its tutorial boxes (`VE01_002_001` to `_004`) did not need the guard or the free-run, which came as text only, and the boxes after the fight (`VE01_002_005` to `_016`) are scenes in the cave.
- `gcrecomp/tools/script-from-log.py` turns the log of such a run into a tape counted from the files the game opened instead of wall seconds. It replays up to the lakebed on EU and then loses its way on the walk to the cave (a walk that depends on the frame the control came back at): the fights and scenes are repeatable to a few dozen frames, the walking between them is not, so no EU tape is kept.

#### The tutorial fight by the short route (all four releases, Linux and Windows; `verify-story.sh --from-map`)

The game allows a save on the world map. One per release, made at Luin's gate once Richter has joined (USA and Japanese rev 0: the long tape replayed up to that map; European: replayed to the lakebed, then driven by hand), lets `scripts/input/load-to-richter.txt` reach the fight in about 8 minutes and `verify-story.sh --from-map --audio` judge it in about 15 (`--windows` for the Windows machine). The Japanese save serves both revisions. Final runs:

| release | theme windows | waves (4) | voice lines |
| --- | --- | --- | --- |
| USA, Linux | 35/37 | 4 | 5 of 7 |
| USA, Windows | 35/37 | 4 | 4 of 5 |
| EU, Linux | 35/37 | 4 | 5 of 6 |
| EU, Windows | 35/37 | 4 | 5 of 7 |
| JP rev 0, Linux | 34/37 | 4 | 4 of 5 |
| JP rev 0, Windows | 36/37 | 4 | 4 of 6 |
| JP rev 1, Linux | 36/37 | 4 | 5 of 6 |
| JP rev 1, Windows | 33/37 | 4 | 4 of 6 |

No bad address and no stall in any of them. A first European run on Windows failed: the door at the end of the cave opened and nothing walked Emil through it; the script now pushes up after the door (one passing run per cell since, so not a measure of how often it holds). `VB69_0601` was found in none of these runs; I did not find out why.

#### Past `VE01_004` (USA, Linux, by hand)

Played on from the end of the tape in the same run (`TOS_SCRIPT_FOLLOW`), 0 bad address, no stall: the skit *Richter's a Nice Guy?*, the save point before the door, the door's scene where Richter leaves (`VS01_020`), a save in slot 02 and a load of it, Marta's scene (`VS01_021`), Tenebrae (`VS01_022`), the pact, the second tutorial fight (a Vortex, `BATTLE/ENEMY/arc423.bin`, theme `MUS_TOSM_B007`, victory `B004`, the arte Demon Fang, level 3), the scene after it (`VE01_007`), up to the skit *Seeing is Believing*. The sound of this part was not judged.

- The save point is the green glyph on the floor, not the crystals: `Save` is greyed out anywhere else.
- After `VS01_021` go straight back to the door: walking away only gets "I can't just leave Marta", and the side passages of the cave are easy to get lost in.
- The pact's choice comes from talking to Tenebrae again (A, "Talk"); **"Don't form a pact" is preselected**, so a mashed A repeats the conversation for ever: D-pad down, then A.

#### Sound of the tutorial fight (USA, JP rev 0, JP rev 1, Linux; `verify-story.sh --audio`)

The run dumps its audio and the log carries the dump's clock (`[dump] frame N: S s`, every 300 frames; `gcrecomp/tools/dump-clock.py` places a frame on the dump). The frame counter is not always the dump's clock. In this run it was, to a tenth of a second (59.9 frames per dump second at speed 1, 239.7 at `speed 4`, all through), and the check below reads the fight where the log's clock puts it (the theme's own start, found by `audio-match.py`, is 2222.10 s of the dump; the clock says 2222.100). In a first run of the same tape (before the clock lines, same build otherwise) the battle theme was 165 s later on the dump than the frame count says (with the `speed 4` stretch taken out), so a first try that placed the fight by its frame read the cave's field theme `MUS_TOSM_D007` instead and looked like a battle theme that never plays; I do not know why the two runs differ (a busy host is the suspect: both ran at `nice -n 19` on a shared machine). The check against the game's own files, one run per release (JP rev 0: the second one):

| | USA | JP rev 0 | JP rev 1 |
| --- | --- | --- | --- |
| battle theme `MUS_TOSM_B016.brstm`, windows of its first 38 s in place (80 % needed) | 32 of 37 | 37 of 37 | 34 of 37 |
| anchor correlation | 0.988 | 0.986 | 0.988 |
| effects `g45:rwsd0:w0..w2`, `g7:rwsd0:w1` (the cries and effects of Richter's group; `brsar-match.py`, score >= 0.5) | 4 of 4 | 4 of 4 | 4 of 4 |
| voice lines streamed in the fight and found in the dump (correlation >= 0.45, the music mixed under them) | 4 of 6 (not `VB16_0301`, `VB69_0601`) | 5 of 7 (not `VB16_0501`, `VB69_0601`) | 4 of 5 (not `VB69_0601`) |

The windows that miss on USA and JP rev 1 (correlation 0.34 to 0.40) are in the first 15 s, where the tutorial's voices and effects are mixed over the theme. Not found is not wrong: the lines missed are short and may be too quiet under the music; I did not look at them further. In the bear fight the archive's `g13` waves (Emil's cries) are found; in the tutorial fight none of them scores 0.5, though Emil attacks as much: his cries there are probably other waves, which I did not trace. Pitch-shifted effects and the volume and pan of every sound have no reference. Not run: EU (no tape) and Windows.
