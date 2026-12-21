# 0001: Wii and PS3 ports in one repository; plain input only

Status: accepted (M0)

## Context

The owner's library has the game on Wii (USA `RT4EAF`, Europe `RT4PAF`, Japan `RT4JAF` revisions 0 and 1, all RVZ) and on PS3 (Dawn of the New World HD, USA and Europe, each an encrypted `.pkg` with a `.rap`). The collection forbids decryption code and keys.

A Wii disc keeps its game in an AES-encrypted partition, and `common`'s RVZ reader refuses it (`disc_wia.cpp`: "Wii discs are not supported"). Implementing it would mean the Wii common key and partition decryption in a repository. A PS3 PKG is encrypted the same way (PKG key, RAP).

## Decision

1. One game repository, `tosdnw-recomp`, one `[[release]]` per platform and region in `dumps.toml`. Revisions of a region are `[[release.dump]]` entries of the same release.
2. Wii input is an **extracted game**: the player extracts the disc with a third-party tool (for example `nodtool extract`, or Dolphin's "Extract Entire Disc") and gives `prepare` the folder. `dump_identify.py` identifies an RVZ/ISO by its clear header and an extracted folder by the SHA-1 of `sys/main.dol`; it reads nothing else.
3. PS3 input is a decrypted game, made with third-party tools. The PKGs in the library are identified by content id and nothing more.
4. Wii first: it is a Gekko-family target that `gcrecomp` already handles (docs/platforms.md). PS3 (Cell PPU, SPU, RSX) stays at identification until a PS3 recompiler exists in the collection.
5. Per-game facts (entry points, hooks, per-region differences) live in `config/`, never in the tools.

## Consequences

- No Wii player is blocked by anything but running one extraction command.
- The `.rvz` files cannot be hashed into an ISO hash here; the Redump SHA-1s in `dumps.toml` come from `nodtool verify` and are informative only.
- All four Wii releases are prepared through the same path, so a fix for one is tested on the others.
