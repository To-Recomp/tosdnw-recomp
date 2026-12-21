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

## Blocker found: MEM2

The generated code builds MEM2 addresses (`lis` with `0x9000` to `0x9340`: 26 uses of `0x90000000`, several of `0x93000000` and `0x93400000`, the top of MEM2). `gcrecomp`'s `Memory` maps only `0x80000000`/`0xC0000000` mirrors of one RAM block (`src/runtime/memory.cpp`), so every MEM2 access would fault. Needed in `gcrecomp` before anything runs: a second 64 MB region at `0x90000000` (and its uncached mirror `0xD0000000`), a Wii `GameConfig` (console type, MEM2 arena bounds in low memory), and Revolution OS names bound by a symbol file (`tools/sdk-identify` with Revolution decompilation maps).

## Not tested

- Linking, booting or running the generated code. Other releases: code generated for none (only function discovery counts above).
- Differences between the USA, Europe and Japan builds beyond sizes and function counts.
- PS3: only the PKG header is read.
