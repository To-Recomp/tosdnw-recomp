# tosdnw-recomp

to-recomp/tosdnw-recomp

Static recompilation of Tales of Symphonia: Dawn of the New World (*Ratatosk no Kishi*): Wii (USA, Europe, Japan rev 0 and 1) and PlayStation 3 HD (USA, Europe). One repository, one release per platform and region. Known dumps and their status: `dumps.toml`. Findings and order of work: `docs/platforms.md`. Decisions: `docs/adr/`.

Status: M1, bring-up of the USA build. The executable is recompiled to C++ (8 468 functions), links against `gcrecomp` (branch `wii-mem2`: MEM2, IPC, an IOS) and boots through OS, IOS, disc and heap initialisation and draws the first screen (the wrist-strap notice); the Wii AX microcode is emulated (tones verified in a WAV dump, not by ear); the host pad drives the Wii Remote reads; USA, Europe and Japan (rev 0, rev 1) reach the title screen (`docs/platforms.md`).

## Tools

- `tools/dump_identify.py dumps.toml <file-or-folder>...`: reads the clear header of a Wii image (RVZ, WIA, ISO), the folder of an extracted Wii game, or a PS3 PKG, and matches it against `dumps.toml`. Read-only, never decrypts. `python3 -m pytest tests`.
- `scripts/regen.sh [--game DIR] [--check]`: builds `gcrecomp_recompiler` (sibling `gcrecomp/`, build dir under `/var/tmp`) and generates the C++ from `DIR/sys/main.dol` into the git-ignored `generated/<gameid>/`; `--check` syntax-checks every file.

- `scripts/build-symbols.sh`: `symbols/rt4eaf.csv` from the `tools/sdk-identify` result and the hand names.
- `scripts/add-unresolved.sh LOG`: adds the addresses of a run's "Unresolved call" lines to `symbols/rt4eaf.extra_funcs.txt`.
- `scripts/hunt-hang.sh --game DIR --build DIR [--runs N] [--secs S] [--busy K]`: boots again and again under CPU load until a run stalls or reads a bad address, and leaves that run alive for a debugger. Races of the scheduler and the interrupt polls show up one boot in ten, only on a busy host.
- `scripts/build-windows.sh [--release ID]`: cross-compiles `tosdnw_boot.exe` for Windows on Linux (Zig 0.17.1 from `tos-recomp`'s pin, SDL3 built from source and linked statically; build tree under `/var/tmp/tosdnw-win`, `TOS_RECOMP_DIR` if `tos-recomp` is not a sibling).
- `scripts/windows-run.sh --game DIR --exe FILE --secs N [--script FILE --shots N --options 'A=1;B=2' --out DIR]`: sends the build and the extracted game to a Windows machine over SSH (alias `win`, rsync), runs it on the physical console (top-recomp's `tools/win_console.ps1`: the default desktop when someone is signed in, the sign-in screen's when nobody is), and brings back the log, the audio dump (`GCRECOMP_DUMP_AUDIO`), the screenshots and `machine.txt`. `packaging/windows/run.ps1` is the Windows side.
- `scripts/verify-audio.sh [--windows]`: plays each Wii release to the title and compares the title music with `Sound/stream/MUS_TOSM_S001.brstm` (`gcrecomp/tools/audio-match.py`); `--windows` runs the games on the Windows machine and judges what they wrote there.
- `scripts/verify-sfx.sh [--windows]`: the same for a sound effect: presses A in the title menu and looks for the archive's waves in the audio dump (`gcrecomp/tools/brsar-match.py`).
- `scripts/verify-battle.sh [--windows]`: LOADs a save made at Luin's inn (one per release; `scripts/input/load-to-battle.txt` says how to make it), walks to the world map, enters Lake Sinoa Cave and fights the first bear and then, with Marta, the second; checks that each fight was reached (the game opened the bear / Marta's model and the battle theme), that its theme is in the dump (`audio-match.py`), that the archive's cries of the fight are (`brsar-match.py`) and that the second fight ends in the victory theme and Lake Sinoa's lakebed. A release without a save is reported as skipped, not passed.
- `scripts/verify-story.sh [--audio]`: plays chapter 1 past the second fight (`scripts/input/chapter1-richter.txt`, a recording: about 70 minutes; the European release is skipped, the tape does not reproduce there) and checks that the story went on (16 files the game opened, in order: Richter in the shop, his scenes, the guards, the tutorial fight, the scenes after it); with `--audio` it also dumps the audio and judges the tutorial fight's sound against the game's files (battle theme, `brsar-match`, voice lines) where the log's `[dump]` clock puts it.
- `scripts/verify-story.sh --from-map [--windows] [--audio]`: only the cave and Richter's tutorial fight, about 15 minutes, on any release, from a world-map save (`scripts/input/load-to-richter.txt`).
- `scripts/input/`: scripts for `TOS_SCRIPT` (`gcrecomp/docs/INPUT_SCRIPT.md`): `title-menu.txt`, `new-game-field-menu.txt`, `load-to-battle.txt`. Do not run two of the verify scripts at once with the same `--workdir`: they write the same WAV files.
- `src/main.cpp` (`tosdnw_boot`, CMake target; build under `/var/tmp`): loads an extracted game and runs it for N seconds with a watchdog. `GCRECOMP_IPC_TRACE=1` and `GCRECOMP_IOS_TRACE=1` log the IPC registers and the IOS requests, `TOSDNW_DUMP=0xADDR` dumps guest memory at the end, `TOSDNW_SCREENSHOT_DIR` receives the `shot` commands of an input script (the directory must exist; `TOSDNW_MAX_SHOTS=N` also saves the first N frames, 3 to 4 MB each, and 0 means no limit: a long run fills the disk), `TOSDNW_PRESS="0x1000@55,0x100@58"` holds PAD buttons for 300 ms at those seconds. The watchdog report lists the guest threads; `GCRECOMP_THREAD_TRACE=1` and `GCRECOMP_SLEEP_TRACE=0xQUEUE` trace thread and queue operations; `TOSDNW_FIND=0xW[,0xW2]` and `TOSDNW_SAVE=0xADDR,0xLEN,FILE` search and save guest memory at the end; `GCRECOMP_MEM2_ARENA_HI=0xADDR` and `GCRECOMP_DI_LATENCY_MS=N` are experiments (arena end, drive latency).

## Providing your game

Wii: extract your disc with a third-party tool on your machine (for example `nodtool extract game.rvz out/`) and give the folder to `prepare`. PS3: decrypt your game with existing tools. This repository contains no decryption code or keys.

Not affiliated with or endorsed by Bandai Namco Entertainment, Nintendo, Sony Interactive Entertainment or any game publisher or developer. This project contains no game files; you bring your own copy of the game.

## AI assistance

This project is developed with the help of AI coding assistants (large language models). A large part of the code, tests, documentation and issues is written by AI agents; the maintainer directs the work and reviews it. The result can still contain mistakes: check what matters to you before relying on it. Generated code is under the same licence as the rest of the repository.

License: GPL v3 (`LICENSE`). Contributions: `CONTRIBUTING.md`.
