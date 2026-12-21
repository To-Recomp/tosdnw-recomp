# tosdnw-recomp

to-recomp/tosdnw-recomp

Static recompilation of Tales of Symphonia: Dawn of the New World (*Ratatosk no Kishi*): Wii (USA, Europe, Japan rev 0 and 1) and PlayStation 3 HD (USA, Europe). One repository, one release per platform and region. Known dumps and their status: `dumps.toml`. Findings and order of work: `docs/platforms.md`. Decisions: `docs/adr/`.

Status: M0, analysis. The four Wii executables load and `gcrecomp`'s function discovery runs on each; no recompiler output yet.

## Tools

- `tools/dump_identify.py dumps.toml <file-or-folder>...`: reads the clear header of a Wii image (RVZ, WIA, ISO), the folder of an extracted Wii game, or a PS3 PKG, and matches it against `dumps.toml`. Read-only, never decrypts. `python3 -m pytest tests`.

## Providing your game

Wii: extract your disc with a third-party tool on your machine (for example `nodtool extract game.rvz out/`) and give the folder to `prepare`. PS3: decrypt your game with existing tools. This repository contains no decryption code or keys.

Not affiliated with or endorsed by Bandai Namco Entertainment, Nintendo, Sony Interactive Entertainment or any game publisher or developer. This project contains no game files; you bring your own copy of the game.

## AI assistance

This project is developed with the help of AI coding assistants (large language models). A large part of the code, tests, documentation and issues is written by AI agents; the maintainer directs the work and reviews it. The result can still contain mistakes: check what matters to you before relying on it. Generated code is under the same licence as the rest of the repository.

License: GPL v3 (`LICENSE`). Contributions: `CONTRIBUTING.md`.
