#!/usr/bin/env python3
"""Check bin/bar-icon-import accepts good bar icons and refuses the rest.

Run with: python3 tests/bar-icon.py
"""

import json
import os
import struct
import subprocess
import sys
import tempfile
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TOOL = ROOT / "bin" / "bar-icon-import"


def png(w, h):
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    raw = b"".join(b"\x00" + b"\x00\x00\x00\x00" * w for _ in range(h))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


SVG = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M4 4h16v16H4z" fill="none" stroke="currentColor"/></svg>'

CASES = {
    # name: (file name, bytes, expected error fragment or None for accepted)
    "svg ok": ("icon.svg", SVG.encode(), None),
    "png ok": ("icon.png", png(64, 64), None),
    "svg sized by width/height": ("wh.svg", b'<svg xmlns="http://www.w3.org/2000/svg" width="32px" height="30"><rect width="32" height="30"/></svg>', None),
    "jpeg renamed .png": ("photo.png", b"\xff\xd8\xff\xe0\x00\x10JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00" + b"\x00" * 64, "PNG or SVG"),
    "text renamed .svg": ("notes.svg", b"just some text, not an image\n" * 4, "PNG or SVG"),
    "empty file": ("empty.png", b"", "empty"),
    "too big": ("big.svg", (SVG[:-6] + "<!--" + "x" * (300 * 1024) + "--></svg>").encode(), "256 KB"),
    "png too small": ("tiny.png", png(8, 8), "at least 16"),
    "png too large": ("huge.png", png(2048, 2048), "at most 1024"),
    "png not square": ("wide.png", png(128, 32), "square"),
    "svg not square": ("wide.svg", b'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 20"/>', "square"),
    "svg with script": ("x.svg", b'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><script>alert(1)</script></svg>', "<script>"),
    "svg with handler": ("x.svg", b'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" onload="x()"/>', "event handlers"),
    "svg with outside link": ("x.svg", b'<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 24 24"><image xlink:href="https://example.com/a.png" width="24" height="24"/></svg>', "link"),
    "svg with entities": ("x.svg", b'<?xml version="1.0"?><!DOCTYPE svg [<!ENTITY a "aaaa">]><svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><text>&a;</text></svg>', "DOCTYPE"),
    "svg without size": ("x.svg", b'<svg xmlns="http://www.w3.org/2000/svg"><rect width="4" height="4"/></svg>', "viewBox"),
}


def run(path, dest):
    out = subprocess.run([sys.executable, "-I", str(TOOL), "--dest", str(dest), str(path)], capture_output=True, text=True, timeout=30)
    return out.returncode, json.loads(out.stdout.strip().splitlines()[-1])


def main():
    failures = []
    with tempfile.TemporaryDirectory(prefix="watchout-bar-icon-") as td:
        tmp = Path(td)
        src = tmp / "src"
        src.mkdir()
        for name, (fname, data, want) in CASES.items():
            dest = tmp / ("dest-" + str(abs(hash(name))))
            p = src / (name.replace(" ", "_").replace("/", "-") + "-" + fname)
            p.write_bytes(data)
            code, res = run(p, dest)
            copied = sorted(os.listdir(dest)) if dest.exists() else []
            if want is None:
                ok = code == 0 and "path" in res and Path(res["path"]).read_bytes() == data and len(copied) == 1
                ok = ok and oct(os.stat(res["path"]).st_mode & 0o777) == "0o600"
            else:
                ok = code == 1 and want.lower() in res.get("error", "").lower() and not copied
            print(("ok   " if ok else "FAIL ") + f"{name}: {res}")
            if not ok:
                failures.append(name)

        # A new upload replaces the previous custom icon.
        dest = tmp / "replace"
        a, b = src / "a.svg", src / "b.png"
        a.write_bytes(SVG.encode())
        b.write_bytes(png(32, 32))
        run(a, dest)
        code, res = run(b, dest)
        left = sorted(os.listdir(dest))
        ok = code == 0 and left == [os.path.basename(res["path"])] and left[0].endswith(".png")
        print(("ok   " if ok else "FAIL ") + f"replaces the previous icon: {left}")
        if not ok:
            failures.append("replace")

    if failures:
        raise SystemExit("bar-icon: failed: " + ", ".join(failures))
    print("bar-icon: OK")


if __name__ == "__main__":
    main()
