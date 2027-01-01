"""Prepare, finish or verify Godot 4.7.2's mobile sprite imports in a disposable copy.

Call optimize.py <stage>, Godot --import, optimize.py <stage> --finish,
Godot --export-..., then optimize.py <stage> --verify. No pixel processing here.
"""
import argparse
import hashlib
import re
import struct
from pathlib import Path

CTEX = struct.Struct("<4s9I2H2I")
LIMIT = re.compile(r"(?m)^process/size_limit=(\d+)$")
SPRITE = re.compile(r"(?:enemy|wagon|loco|mission|turret)_.*_(?:body|parts|shadow)\.png")


def check(ok, why):
    if not ok:
        raise ValueError(why)


def safe(path, root):
    check(path.resolve().is_relative_to(root) and path.stat().st_nlink == 1, f"Expected private copy: {path}")


def sprites(root):
    for png in sorted((root / "assets/sprites").glob("*.png")):
        if not SPRITE.fullmatch(png.name):
            continue
        with png.open("rb") as f:
            hdr = f.read(24)
        check(hdr[:8] == b"\x89PNG\r\n\x1a\n", png)
        w, h = struct.unpack_from(">II", hdr, 16)
        if max(w, h) < 512:
            continue
        check(w % 2 == h % 2 == 0, png)
        sidecar = png.with_suffix(".png.import")
        text = sidecar.read_text(encoding="utf-8-sig")
        check('importer="texture"' in text and 'compress/mode=0' in text and
              "mipmaps/generate=false" in text and len(LIMIT.findall(text)) == 1, sidecar)
        dest = re.search(r'^path="res://\.godot/imported/([^/\\"]+\.ctex)"$', text, re.M)
        check(dest and dest[1].startswith(png.name + "-"), sidecar)
        yield sidecar, text, root / ".godot/imported" / dest[1], w, h


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", type=Path)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--finish", action="store_true")
    group.add_argument("--verify", action="store_true")
    args = parser.parse_args()
    root = args.stage.resolve()
    check(root.is_absolute() and (root / "project.godot").is_file(), "Provide a temporary project copy")
    entries = list(sprites(root))
    check(entries, "No eligible ROW sprites in stage")
    total = physical = packed = changed = 0
    for sidecar, text, dest, w, h in entries:
        limit = max(w, h) // 2
        total += w * h * 4
        physical += w * h
        if not (args.finish or args.verify):
            updated = LIMIT.sub(f"process/size_limit={limit}", text)
            if text != updated:
                safe(sidecar, root)
                sidecar.write_bytes(updated.encode("utf-8"))
                # An old .ctex may be accepted by --import after copying a warm cache.
                if dest.exists():
                    safe(dest, root)
                    dest.unlink()
                changed += 1
            continue
        check(LIMIT.findall(text) == [str(limit)], f"Prepare first: {sidecar}")
        packed += dest.stat().st_size
        safe(dest, root)
        with dest.open("r+b" if args.finish else "rb") as f:
            header = CTEX.unpack(f.read(CTEX.size))
            check(header[:2] == (b"GST2", 1) and header[9:14] == (2, w//2, h//2, 0, 5),
                  f"Unexpected 4.7.2 WebP import: {dest} {header}")
            if header[2:4] != (w, h):
                check(args.finish and header[2:4] == (w // 2, h // 2), f"Wrong logical extent: {dest} {header}")
                # CompressedTexture2D::_load_data uses two separate uint32s for the
                # logical draw size. Do not touch the encoded payload or atlas JSON.
                f.seek(8)
                f.write(struct.pack("<II", w, h))
                changed += 1
        # Keep EditorFileSystem's single-destination import cache consistent.
        cache = dest.with_suffix(".md5")
        safe(cache, root)
        old = cache.read_text(encoding="utf-8")
        digest = hashlib.md5(dest.read_bytes(), usedforsecurity=False).hexdigest()
        new, count = re.subn(r'^dest_md5="[0-9a-f]{32}"$', f'dest_md5="{digest}"', old, flags=re.M)
        check(count == 1, f"Unexpected import cache: {cache}")
        if old != new:
            check(args.finish, f"Refresh import cache with --finish: {cache}")
            cache.write_bytes(new.encode("utf-8"))
    print(f"sprites={len(entries)} changed={changed} raw_RGBA8_MiB={total/2**20:.2f} "
          f"mobile_RGBA8_MiB={physical/2**20:.2f} ctex_MiB={packed/2**20:.2f}")


if __name__ == "__main__":
    main()
