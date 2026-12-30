#!/usr/bin/env python3
"""Convert gamedb.json into a compact binary plist for Cathode.

Usage (WSL):  python3 tools/convert_gamedb.py gamedb.json Resources/gamedb.plist

Output: dict  SERIAL -> [name, developer, publisher, genre, year(int), maxPlayers(int)]
Keys are every `serial` and every entry of `codes`, uppercase, e.g. SLUS-00006.
Region is NOT stored; the app derives it from the serial prefix / name tag.
"""
import json, plistlib, sys, os, re

def norm(s):
    s = (s or "").strip().upper().replace("_", "-")
    return s

def as_int(v):
    try:
        return int(v)
    except (TypeError, ValueError):
        return 0

def main():
    src = sys.argv[1] if len(sys.argv) > 1 else "gamedb.json"
    dst = sys.argv[2] if len(sys.argv) > 2 else os.path.join("Resources", "gamedb.plist")
    with open(src, "r", encoding="utf-8") as f:
        data = json.load(f)
    out = {}
    for e in data:
        year = 0
        m = re.match(r"^(\d{4})", e.get("releaseDate") or "")
        if m:
            year = int(m.group(1))
        row = [
            e.get("name") or "",
            e.get("developer") or "",
            e.get("publisher") or "",
            e.get("genre") or "",
            year,
            as_int(e.get("maxPlayers")),
        ]
        keys = set()
        if e.get("serial"):
            keys.add(norm(e["serial"]))
        for c in e.get("codes") or []:
            if c:
                keys.add(norm(c))
        for k in keys:
            if k and k not in out:      # first entry wins
                out[k] = row
    os.makedirs(os.path.dirname(os.path.abspath(dst)), exist_ok=True)
    with open(dst, "wb") as f:
        plistlib.dump(out, f, fmt=plistlib.FMT_BINARY)
    print("entries: %d, size: %.2f MB -> %s" % (len(out), os.path.getsize(dst) / 1048576.0, dst))

if __name__ == "__main__":
    main()
