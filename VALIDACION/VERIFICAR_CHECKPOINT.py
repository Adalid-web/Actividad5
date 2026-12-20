#!/usr/bin/env python3
"""Manifest verification adapted to the actual AgroSmart source repository."""
from pathlib import Path
import hashlib
import subprocess
import sys

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "MANIFIESTO_SHA256.txt"

def source_files():
    listing = subprocess.check_output(
        ["git", "-c", f"safe.directory={ROOT.as_posix()}", "-C", str(ROOT),
         "ls-files", "-z", "--cached", "--others", "--exclude-standard"]
    ).decode("utf-8").split("\0")
    for name in sorted(set(listing)):
        path = Path(name)
        if not name or path.name == MANIFEST.name:
            continue
        if path.parts[0] in {"build", "evidence", "env", ".dart_tool", ".idea", ".git"}:
            continue
        if path.suffix in {".apk", ".aab", ".jks", ".keystore", ".sqlite", ".db"}:
            continue
        if path.name in {"local.properties", "key.properties", ".env"}:
            continue
        if (ROOT / path).is_file():
            yield path

def contenido():
    return "".join(
        hashlib.sha256((ROOT / path).read_bytes()).hexdigest()
        + "  " + path.as_posix() + "\n" for path in source_files()
    )

if __name__ == "__main__":
    actual = contenido()
    if "--generar" in sys.argv:
        MANIFEST.write_text(actual, encoding="utf-8")
    if not MANIFEST.exists() or MANIFEST.read_text(encoding="utf-8") != actual:
        sys.exit("Manifiesto de fuentes no coincide.")
    print(f"Manifiesto: {len(actual.splitlines())} archivos de fuentes verificados.")
    print("release_ready=NO. La compilacion y las pruebas se ejecutan por separado.")
