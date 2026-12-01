#!/usr/bin/env python3
"""Native messaging host for the isolated ChatGPT Chromium profile."""

import json
import os
from pathlib import Path
import struct
import subprocess
import sys
from tempfile import NamedTemporaryFile
from urllib.parse import urlsplit

NAME = "org.archmeros.open_link"
# The manifest's public key keeps this extension ID independent of its install path.
ORIGIN = "chrome-extension://abiiobiekmdknnikodebheomgmilkbdo/"
HEADER = struct.Struct("=I")


def register(profile):
    hosts = Path(profile) / "NativeMessagingHosts"
    hosts.mkdir(parents=True, exist_ok=True)
    target = hosts / (NAME + ".json")
    manifest = json.dumps({
        "name": NAME, "description": "Open a web link with the desktop default",
        "path": str(Path(__file__).resolve()), "type": "stdio", "allowed_origins": [ORIGIN],
    }) + "\n"
    if target.is_file() and target.read_text() == manifest:
        return
    with NamedTemporaryFile(mode="w", dir=hosts, delete=False) as tmp:
        tmp.write(manifest)
    os.replace(tmp.name, target)


def open_message(stream):
    (size,) = HEADER.unpack(stream.read(HEADER.size))
    if not 0 < size <= 64 * 1024:
        return False
    payload = stream.read(size)
    if len(payload) != size:
        return False
    url = json.loads(payload)["url"]
    if not isinstance(url, str) or not url.isprintable():
        return False
    target = urlsplit(url)
    if target.scheme not in {"http", "https"} or not target.hostname:
        return False
    return subprocess.run(["gio", "open", url], stdin=subprocess.DEVNULL,
                          stdout=subprocess.DEVNULL).returncode == 0


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--register":
        register(sys.argv[2])
    elif sys.argv[1:2] == [ORIGIN]:
        try:
            ok = open_message(sys.stdin.buffer)
        except (OSError, ValueError, KeyError, TypeError, struct.error):
            ok = False
        reply = json.dumps({"ok": ok}).encode()
        sys.stdout.buffer.write(HEADER.pack(len(reply)) + reply)
    else:
        sys.exit(1)
