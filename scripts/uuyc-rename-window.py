#!/usr/bin/env python3
"""Rename the host window title from "UU Remote Linux host (unofficial)" to
"uuyc Linux" by patching the string inside the binary in place.

The replacement is shorter, so the rest of the bytes are NUL padded: the
length of the binary does not change and nothing else moves.

Usage: sudo uuyc-rename-window [binary]   (default /usr/bin/uuremote-server)
"""

import os
import shutil
import sys

OLD = b"UU Remote Linux host (unofficial)"
NEW = b"uuyc Linux"
DEFAULT_BIN = "/usr/bin/uuremote-server"
BACKUP_DIR = "/usr/local/share/uuyc"


def main() -> int:
    path = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_BIN
    if not os.path.isfile(path):
        print(f"error: {path} tidak ada", file=sys.stderr)
        return 1

    with open(path, "rb") as fh:
        data = fh.read()

    hits = data.count(OLD)
    if not hits:
        if NEW + b"\0" * (len(OLD) - len(NEW)) in data:
            print("judul sudah 'uuyc Linux'.")
            return 0
        print(f"error: string '{OLD.decode()}' tidak ditemukan di {path}", file=sys.stderr)
        return 1

    os.makedirs(BACKUP_DIR, exist_ok=True)
    backup = os.path.join(BACKUP_DIR, os.path.basename(path) + ".orig")
    if not os.path.exists(backup):
        shutil.copy2(path, backup)
        print(f"backup: {backup}")

    padded = NEW + b"\0" * (len(OLD) - len(NEW))
    data = data.replace(OLD, padded)

    tmp = path + ".new"
    with open(tmp, "wb") as fh:
        fh.write(data)
    shutil.copymode(path, tmp)
    os.replace(tmp, path)
    print(f"judul jendela diganti jadi '{NEW.decode()}' ({hits} tempat).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
