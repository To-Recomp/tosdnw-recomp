# Tales of Symphonia: Dawn of the New World recomp

## Language

- **Release**: one platform and one region or revision of the game (`wii-us`, `wii-jp`, `ps3-eu`); the unit the launcher installs. Listed in `dumps.toml`.
- **Dump**: a file or folder the player owns that holds a release. Always `retail` today.
- **Dawn of the New World** (Wii, 2008; Japan: *Tales of Symphonia: Ratatosk no Kishi*): the sequel to Tales of Symphonia. Not the GameCube game, which lives in `tos-recomp`.
- **Dawn of the New World HD**: the 2014 PlayStation 3 port, sold in the *Tales of Symphonia Chronicles* store listing (content `…TOSRATATOSKHDD01`). Same story, other engine build: treat it as its own program.
- **Extracted game**: a Wii disc turned into plain folders (`sys/boot.bin`, `sys/main.dol`, `sys/apploader.img`, `files/`) by a third-party tool on the player's machine. The only Wii input `prepare` will accept (docs/adr/0001).
- **Decrypted game**: the PS3 equivalent (decrypted ISO or `PS3_GAME` folder).
- **Rev 1**: the second Japanese Wii disc (`RT4JAF` version 1). USA and Europe have one revision each.

## Rules

- Nothing derived from a game is committed: no ROM, no executable, no disassembly, no extracted data. Hashes in `dumps.toml` are the only game-related facts.
- No decryption code or keys (collection rule). Wii partitions and PS3 PKGs are never decrypted here.
