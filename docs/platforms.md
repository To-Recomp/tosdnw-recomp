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

Input: `KPADRead` (`0x801725D4`, named) and `WPADProbe` (`0x801659C0`, named; the game's pad reader drops the sample when it does not return 0) answer from the host pad (`gcrecomp/src/os/wpad_funcs.cpp`: D-pad, A, B, X to 1, Y to 2, Start to +, Z to -, left stick to the Nunchuk stick, R to the Nunchuk Z button, L to its C button; no HOME key; one `KPADStatus` per call, no pointer, no accelerometer). A **Nunchuk is attached**: after the movie the title shows "Press A and B" only once the stick is there, and with no Nunchuk it says "Please connect the Nunchuk to the Wii Remote." (`GCRECOMP_WII_EXTENSION=none` removes it). The title needs A and B **held together** for a moment (`press A+B hold=200` in a `TOS_SCRIPT`, see `scripts/input/title-menu.txt`); a press of A alone, or of both for a few frames, does nothing. `TOSDNW_PRESS="0x100@20,0x1000@23"` holds PAD bits (A `0x100`, Start `0x1000`) for 300 ms at those seconds (through `g_pad_inject`, because the window layer rewrites `g_pad` each frame).

Path past the title (USA, verified by screenshots): A+B held, the menu NEW GAME / LOAD / OPTIONS, A on NEW GAME, "Load clear data from Tales of Symphonia for the Nintendo GameCube to receive a reward?" (the default Yes loops on "There is no Memory Card in Slot A"; **No** with the D-pad then A goes on), the narrated intro and the first scene in Palmacosta (about 215 s into the run). Not tested: gameplay beyond that scene, load, options, how the movie's and the game's sound actually sounds (see "Wii AX audio"), saves, the other THP movies, Wii Remote pointer and motion, a Windows run, a check of the GP output against Dolphin. `tos-recomp` has not been regenerated or run against the generator changes of this branch (tail-call split, jump tables, SPR hooks) nor the alarm fix.

## The other releases

`scripts/port-symbols.py` of `tos-recomp` carries the names from the USA build: 294 of 305 names for Europe (`symbols/rt4paf.csv`), 297 for the Japanese builds (`rt4jaf.csv` for rev 0, `rt4jaf1.csv` for rev 1; same game id, so the release id is passed to `scripts/regen.sh --game extracted/wii-jp0 --release rt4jaf`). The rejected ones are listed by the tool (`--report`). Code generated and built for all three.

- **Europe (RT4PAF):** boots like the USA build, same movie, same title screen.
- **Europe (RT4PAF):** the same as the USA build, rebuilt with the AI fix: the opening movie plays (1 675 distinct frames in a 90 s run) up to the title.
- **Japan (RT4JAF rev 0 and rev 1):** reaches the title screen (Japanese text drawn correctly) and plays the opening movie, headless and with `TOSDNW_PRESS`. Two things differed from the USA build. (1) The text of "Checking Wii system memory" is drawn with a Japanese font: `font1.bin` is a cabinet holding a 3.67 MB TPL, and the loader (`0x80081630`) allocates `0x3804E0` bytes from the last MEM2 heap (`0x93034000`..arena end: the three heaps before it are fixed at `0x32000`, `0x1200000` and `0x1E00000`, the last takes the rest of the arena, so its size depends on `OSGetMEM2ArenaHi`). With the old arena end `0x933E0000` that heap is 3.84 MB, the allocation failed, the loader stored NULL and the text drawer relocated address 0 (`Bad address` at `0x41460002`). `gcrecomp` now defaults the arena end to `0x93600000` (`hw::WII_MEM2_ARENA_DEFAULT_HI`, override `GCRECOMP_MEM2_ARENA_HI`); this value is inferred (enough for the 3.67 MB font plus what is already in the heap), not measured on a console. (2) The earlier hang in the IPC library (`0x800C2A78`, "freeDvdContext.inUse is true", a `b .` loop) was not a full ring: with the arena enlarged but the IOS heap still at `0x933E0000`, the font data overwrote the IPC request blocks there. The IOS heap now follows the arena end. `KPADRead`, `KPADInit` and `AIRegisterDMACallback` are named by hand in `rt4jaf.manual.csv` / `rt4jaf1.manual.csv` (addresses in the CSVs), so the host pad works there too.

## Wii AX audio

`DSPInit` (`0x801399DC` USA) is no longer named: its HLE only printed, so the SDK's `__DSPHandler` was never registered on interrupt 7 and the DSP task never ran. Unnamed, the SDK's own DSP code boots the emulated DSP ROM, uploads the game's microcode (crc `347112BA`, the Wii AX microcode) and receives its interrupts. `gcrecomp` (`src/audio/ax_hle.cpp`, `AxUcode` with `kCrcWii` / `kCrcWiiLater`) models that microcode: 3 ms frames (96 samples), command ids 0x00-0x0E (setup, process voice list, aux mix, compressor, output, Wiimote output, end), a parameter block without the updates section, voices read from main memory (MEM1/MEM2, no ARAM on a Wii), 29-bit physical addresses. The command ids and the parameter block layout were checked against the lists the game sends (`GCRECOMP_AX_TRACE=1`: 0 unknown commands over 18 000 lists). The Wiimote speaker buses are left silent. Other Wii microcode builds (other crcs) are not modelled.

Opening movie sound: the earlier "silent movie" was a wrong reading. The movie (`Movie/op.thp`) starts about 32 s into a run without input; before that the logos are silent. THP decodes its audio on the CPU and feeds the AI DMA from its own callback (`0x8009E204`), which chains the AX callback and mixes AX's block into the THP block (`0x8009DE20`); that works with the real DSP init. Checked against the movie's audio track decoded by ffmpeg (`gcrecomp/tools/audio-match.py`): the dump (`GCRECOMP_DUMP_AUDIO`) matches with normalised correlation 0.9999 at several points over 75 s, and so does a recording of the real SDL sink made with `gcrecomp/tools/audio-capture.sh`/`parec` (0.9998). About 5 % of the 1 s windows differ (movie seconds 17-24, and the first second): the capture is missing 100-300 samples there (dropped audio blocks); `AI` underruns stay 0. Cause not established (a guess: THP drops frames when the host is late). Dropped blocks (corrected): THP has no code that discards audio. What I first read as skipped samples (a positive shift) was the sign of the shift read the wrong way: every event of every run (quiet, loaded, SDL recording) is audio *inserted* late, silence of 40-400 samples at arbitrary sizes, not whole blocks. THP's mixer (`0x8009DE20`, called from the callback `0x8009E204`) takes samples from a 3-slot ring of decoded frames (about 1067 samples each; slots at `0x804E1450`.., producer index `+384`, consumer index `+388` of the player at `0x804E12F0`); when the current slot ends mid-block and the next one is empty, the rest of the block is the AX block alone, i.e. silence. The producer, `AudioDecode` (`0x8009ED44`, one frame per loop of the player at `0x8009F43C`), returned 0 every time (checked in a run, no 3 = "slot full"). A probe at the callback entry (temporary, not committed) showed the ring never below 350-600 buffered samples in a quiet run, so a drop needs the decoding thread to stall for about 11 ms or more. The VI model does not lose retraces here (0 missed of 5 943 in a loaded run), and `GCRECOMP_AI_BLOCKLOG=1` shows each THP block played once. Under 8-16 busy loops the movie lags and silence is inserted dozens of times (96.6 % of 0.1 s windows still match); in quiet runs the count was 5, 0, 0 and 0 (the recording of the real SDL sink: none). The only remedy found would be a faster or higher-priority emulator thread; I made no change. The one run with 5 events in a quiet run is not explained.

Title music: the title screen streams `Sound/stream/MUS_TOSM_S001.brstm` (seen in the disc reads), played by AX voices. Decoded by ffmpeg and compared with `tools/audio-match.py --from 50` against a USA dump: the 37 windows (1 s) inside the file all match at the first look (normalised correlation 1.0000 at the anchor); the 3 after it are past the end of the 42 s file (a loop). Least-squares gain 0.743 (the game's volume path), residual 31-49 dB below the signal at five points (the rest is not explained: a resampler or mixing difference, or other sounds). The same check on EU and JP rev 0 (same track, same result: 37 windows inside the file, 3 past its end). JP rev 1 and the other tracks were not checked; no sound effects.

Not verified: JP rev 1 title music, Windows, the Wiimote speaker, aux effects (reverb), the old Wii microcode builds, sound effects and the sequenced (BRSAR) sounds against a reference.

## Next steps, in order

1. New game and the first field map; compare the picture with Dolphin.
2. (done) The Japanese builds reach the title.
3. Name the thread, message, mutex and alarm functions the game uses that `identify` did not find (`OSCreateThread`, `OSInitMessageQueue`, ...), by hand with `strxref.py` / `sdaxref.py` evidence, so the scheduler HLE serves them.
4. Regenerate and run `tos-recomp` against this branch of `gcrecomp` (tail-call split, jump tables, SPR hooks, alarm fix).
5. NAND save data; the Wii Remote pointer and motion.
6. Listen to the game's own sound (BRSAR streams) and compare it with Dolphin.

## Not tested

- Anything past the title screen on the USA build. Other releases: code generated for none (only function discovery counts above).
- Differences between the USA, Europe and Japan builds beyond sizes and function counts.
- PS3: only the PKG header is read.

Audio under host load (measured): the AI DMA is now advanced by a scheduler timer (longest poll gap 17-23 ms before, at most 3.8 ms after), with the lead unchanged at 60 ms (24 ms was tried; in loaded runs 8 ms was worse, 60 ms no worse). Neither removed the silent gaps in the movie sound when the host is busy: runs with four busy loops gave 56 gap events before and 48, 19 and 14 after, and the same load with the lead at 8 ms or 60 ms gave 22 and 32, 9 and 3 (one run in that series hung at boot, see below). The run-to-run spread is larger than any effect; idle wakes were at most 5.6 ms late, the renderer wait exceeded 4 ms twice in 120 s. I could not tie the gaps to one cause; they appear only when the host is loaded (the quiet-run events had a load average of 10 from other jobs). Not fixed.

Boot hang found on the way: with the real DSP init, the 256K-memory-operation poll could deliver the DSP interrupt inside `reschedule()`, which holds the scheduler lock; the handler's `OSSendMessage` then locked it again (about 1 boot in 10 under load, a deadlock in `put_message`). `sched::interrupts_enabled()` is now false inside a scheduler call.

EU boot failure (`Bad address: 0x52543450` from `func_8019C2D4`, or a hang before the SND init): found and fixed. The poll every 256K memory operations delivered the AI and DSP interrupts on `g_ctx`, the main thread's context, whatever guest thread ran; the handler's scheduler calls then recorded that context as the running thread's, and the next interrupt used the main thread's registers as the "interrupted" ones. It is now `sched::current_context()`. Before the fix, 5 of 5 EU boots under four busy loops (with `GCRECOMP_AX_TRACE` and the audio dump) failed within the first 12 runs; after it 40 of 40 EU, 15 of 15 JP rev 0 and 15 of 15 USA boots were clean. I did not identify which guest read the null pointer (the trace of the faulting thread was never obtained), so the link between the aliasing and that fault is the before/after count, not a traced cause. JP rev 1 was not run in this series.

Second lock deadlock, found with a 150 s USA run under load: `~Op` decremented the busy counter before `sync_all()` wrote guest memory under the scheduler lock, so the 256K-operation poll delivered the DSP interrupt there and its `OSSendMessage` locked again (gdb: `os_lock_mutex` -> `sync_all` -> `dsp_poll` -> handler -> `put_message`). `sync_all` and `exit_current` now count as busy. 12 of 12 USA runs of 150 s under four busy loops were clean afterwards (the run before the fix stalled in the first 3).

Title music, four releases, after these fixes (Start pressed at 70 s and 75 s, 150 s run, audio dump compared with `MUS_TOSM_S001.brstm` for 85-115 s, load average 7-10 from other jobs): every window inside the file matches in EU, JP rev 0 and JP rev 1 (27 of 29, the other two are past the end of the 42 s file); USA 26 of 29 (one 6 ms event at 103 s). JP rev 0 had matched nothing before: the scheduler's AI tick raised the AI interrupt without the DSP interrupt that the poll points deliver right after it, and the AX library then dropped frames (shifts of whole 3 ms blocks). The tick now delivers the pending DSP interrupt too (`dsp_deliver_pending`).

Not found: which guest read the null pointer of the EU failure. After the context fix it no longer occurs, so it cannot be traced.

Sound effect check (`scripts/verify-sfx.sh`, `gcrecomp/tools/brsar-match.py`): the title music uses two AX voices, and the first effect appears when A is pressed in the title menu (pressed at 78 s): a third voice, ADPCM from MEM2, not looped, about 0.57 s. The tool decodes the 690 mono waves of the sound archive itself and slides them over the capture: the best match is `g0:rwsd0:w1` (0.57 s) at 78.2 s in USA, EU, JP rev 0 and JP rev 1, normalised correlation 0.89 (0.890, 0.894, 0.890, 0.891) with the music playing over it, least-squares gain 0.526 in all four. The next best wave scores below 0.5. This confirms the sample data, the ADPCM decoding, the start time and that exactly this wave plays. It does not check the amplitude and pan (the gain 0.526 has no reference: I did not compare with another emulator), the effects of other scenes, pitch-shifted voices (the matcher does not find those), the 11 stereo waves, or sequenced music (RSEQ). The title menu played only this one effect in 170 s of presses, so most of the 690 waves were never exercised.

More effects (`scripts/verify-sfx.sh`, `scripts/input/title-menu.txt`): the title menu's cursor movement is `g0:rwsd0:w0` (0.17 s, one voice, no pitch change): correlation 0.97-0.98 at 111.07 s and 115.07 s (D at 111 s, U at 115 s) on USA, EU, JP rev 0 and JP rev 1, gain 0.52-0.53, the same gain as the confirm effect (`w1`, 0.86-0.89 at 119.08 s). The three checks pass on the four releases with a load average of 16-23 on the host. A cursor move inside the Yes/No dialog scored 0.73 with gain 0.38 (one run, USA): not explained (volume of that menu, or another sound over it). The other presses of the flow (the dialog text, the narration, the first scene) matched no wave of the archive above 0.62, the narration and the music being streams (`Sound/stream`), not archive waves; I have not looked for them in the stream files.
