import hashlib
import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import dump_identify as di  # noqa: E402

RELEASES = [
    {"id": "wii-jp", "dump": [
        {"name": "rev0", "kind": "retail", "game_id": "RT4JAF", "version": 0, "main_dol_sha1": hashlib.sha1(b"r0").hexdigest()},
        {"name": "rev1", "kind": "retail", "game_id": "RT4JAF", "version": 1, "main_dol_sha1": hashlib.sha1(b"r1").hexdigest()},
    ]},
    {"id": "ps3-us", "dump": [{"name": "pkg", "kind": "retail", "content_id": "UP0700-NPUB31194_00-TOSRATATOSKHDD01"}]},
]


def disc_header(game_id=b"RT4JAF", version=0, wii=True) -> bytes:
    h = bytearray(0x80)
    h[0:6] = game_id
    h[7] = version
    struct.pack_into(">I", h, 0x18 if wii else 0x1C, di.WII_MAGIC if wii else di.GC_MAGIC)
    h[0x20:0x28] = b"TALES OF"
    return bytes(h)


def test_revisions_of_one_game_id_match_different_dumps(tmp_path):
    for version, name in ((0, "rev0"), (1, "rev1")):
        iso = tmp_path / f"{version}.iso"
        iso.write_bytes(disc_header(version=version))
        assert di.match(di.identify(iso), RELEASES)["dump"] == name


def test_rvz_header_is_read_at_0x58(tmp_path):
    rvz = tmp_path / "g.rvz"
    rvz.write_bytes(b"RVZ\x01" + bytes(0x54) + disc_header(version=1))
    info = di.identify(rvz)
    assert (info["container"], info["game_id"], info["version"]) == ("RVZ", "RT4JAF", 1)


def test_unknown_revision_is_not_listed(tmp_path):
    iso = tmp_path / "x.iso"
    iso.write_bytes(disc_header(version=2))
    assert di.match(di.identify(iso), RELEASES) is None


def test_non_disc_is_an_error(tmp_path):
    iso = tmp_path / "x.iso"
    iso.write_bytes(bytes(0x80))
    assert "error" in di.identify(iso)


def test_extracted_folder_needs_dol_and_files(tmp_path):
    (tmp_path / "sys").mkdir()
    (tmp_path / "sys" / "boot.bin").write_bytes(disc_header())
    assert "main.dol" in di.identify(tmp_path)["error"]
    (tmp_path / "sys" / "main.dol").write_bytes(b"r1")
    (tmp_path / "sys" / "apploader.img").write_bytes(b"")
    (tmp_path / "files").mkdir()
    info = di.identify(tmp_path)
    assert "error" not in info


def test_extracted_revision_is_told_by_dol_hash_not_header_version(tmp_path):
    # boot.bin of a partition says version 0 even for rev 1
    (tmp_path / "sys").mkdir()
    (tmp_path / "sys" / "boot.bin").write_bytes(disc_header(version=0))
    (tmp_path / "sys" / "main.dol").write_bytes(b"r1")
    (tmp_path / "sys" / "apploader.img").write_bytes(b"")
    (tmp_path / "files").mkdir()
    assert di.match(di.identify(tmp_path), RELEASES)["dump"] == "rev1"


def test_pkg_content_id_and_truncation(tmp_path):
    head = bytearray(0x80)
    head[0:4] = b"\x7fPKG"
    struct.pack_into(">Q", head, 0x18, 0x100)
    head[0x30:0x30 + 36] = b"UP0700-NPUB31194_00-TOSRATATOSKHDD01"
    pkg = tmp_path / "a.pkg"
    pkg.write_bytes(bytes(head) + bytes(0x80))
    info = di.identify(pkg)
    assert di.match(info, RELEASES)["release"] == "ps3-us"
    pkg.write_bytes(bytes(head))
    assert "truncated" in di.identify(pkg)["error"]
