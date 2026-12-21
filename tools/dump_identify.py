#!/usr/bin/env python3
"""Identify a Dawn of the New World dump from the player's library and match it against dumps.toml.

Reads plain header fields only; never writes, never decrypts.

    dump_identify.py dumps.toml <file-or-folder> [...]

Accepted inputs:
  .rvz / .wia / .iso / .wbfs-free images   Wii disc header (first 0x80 bytes, stored in clear in RVZ and WIA too).
  folder holding sys/boot.bin              a Wii disc extracted by a third-party tool (the input of `prepare`).
  .pkg                                     PS3 package header (content id, size); the data inside stays encrypted.

A Wii header is matched on (game_id, version); an extracted folder on the SHA-1 of sys/main.dol; a PKG on its content id. Exit status is 1 when something is not listed.
"""
from __future__ import annotations

import hashlib
import struct
import sys
import tomllib
from pathlib import Path

WII_MAGIC = 0x5D1C9EA3
GC_MAGIC = 0xC2339F3D
IMAGE_EXT = {".rvz", ".wia", ".iso"}


def parse_disc_header(h: bytes) -> dict:
    """Fields of the 0x80-byte disc header shared by GameCube and Wii images."""
    if len(h) < 0x80:
        return {"error": "disc header truncated"}
    wii = struct.unpack_from(">I", h, 0x18)[0] == WII_MAGIC
    gc = struct.unpack_from(">I", h, 0x1C)[0] == GC_MAGIC
    if not (wii or gc):
        return {"error": "no Wii or GameCube magic in the disc header"}
    return {
        "platform": "wii" if wii else "gamecube",
        "game_id": h[0:6].decode("ascii", "replace"),
        "disc": h[6],
        "version": h[7],
        "title": h[0x20:0x60].split(b"\0")[0].decode("ascii", "replace"),
    }


def image_header(path: Path) -> dict:
    with path.open("rb") as f:
        magic = f.read(4)
        if magic in (b"RVZ\x01", b"WIA\x01"):
            f.seek(0x58)  # file head (0x48) + dtype, compression, level, chunk size (16)
            info = {"container": magic[:3].decode()}
        else:
            f.seek(0)
            info = {"container": "ISO"}
        info.update(parse_disc_header(f.read(0x80)))
    return info


def folder_header(path: Path) -> dict:
    boot = path / "sys" / "boot.bin"
    info = {"container": "extracted folder", **parse_disc_header(boot.read_bytes()[:0x80])}
    missing = [n for n in ("sys/main.dol", "sys/apploader.img", "files") if not (path / n).exists()]
    if missing:
        info["error"] = f"{', '.join(missing)} missing"
    else:
        # The partition's own boot.bin carries version 0 on every revision (Japan rev 1 included), so an extracted
        # folder is told apart by the hash of its executable.
        info["main_dol_sha1"] = hashlib.sha1((path / "sys" / "main.dol").read_bytes()).hexdigest()
    return info


def pkg_header(path: Path) -> dict:
    with path.open("rb") as f:
        head = f.read(0x80)
    if head[:4] != b"\x7fPKG":
        return {"error": "not a PS3 package"}
    total = struct.unpack_from(">Q", head, 0x18)[0]
    info = {
        "platform": "playstation3",
        "container": "PKG (encrypted data: the player must supply the decrypted game)",
        "content_id": head[0x30:0x54].rstrip(b"\0").decode("ascii", "replace"),
        "pkg_total_size": total,
    }
    if total != path.stat().st_size:
        info["error"] = f"size {path.stat().st_size} differs from the header total {total}: truncated or padded"
    return info


def identify(path: Path) -> dict:
    info: dict = {}
    if path.is_dir():
        info.update(folder_header(path) if (path / "sys" / "boot.bin").is_file() else {"error": "no sys/boot.bin"})
    else:
        info["size"] = path.stat().st_size
        ext = path.suffix.lower()
        if ext in IMAGE_EXT:
            info.update(image_header(path))
        elif ext == ".pkg":
            info.update(pkg_header(path))
        else:
            info["error"] = f"unsupported extension {ext or '(none)'}"
    return info


def match(info: dict, releases: list[dict]) -> dict | None:
    if "error" in info:
        return None
    for rel in releases:
        for dump in rel.get("dump", []):
            if "content_id" in dump:
                ok = dump["content_id"] == info.get("content_id")
            elif "main_dol_sha1" in info:
                ok = dump.get("main_dol_sha1") == info["main_dol_sha1"]
            else:
                ok = (dump.get("game_id"), dump.get("version")) == (info.get("game_id"), info.get("version"))
            if ok:
                return {"release": rel["id"], "dump": dump["name"], "kind": dump["kind"]}
    return None


def walk(args: list[str]):
    for a in args:
        p = Path(a)
        if p.is_dir() and not (p / "sys" / "boot.bin").is_file():
            for q in sorted(p.rglob("*")):
                if q.is_file() and q.suffix.lower() in IMAGE_EXT | {".pkg"}:
                    yield q
        else:
            yield p


def main(argv: list[str]) -> int:
    if len(argv) < 3:
        print(__doc__, file=sys.stderr)
        return 2
    with open(argv[1], "rb") as f:
        releases = tomllib.load(f).get("release", [])
    unlisted = 0
    for path in walk(argv[2:]):
        info = identify(path)
        m = match(info, releases)
        unlisted += m is None
        print(path)
        for k, v in info.items():
            print(f"  {k}: {v}")
        print(f"  match: {m if m else 'NOT LISTED in dumps.toml'}")
    return 1 if unlisted else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
