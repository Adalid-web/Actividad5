#!/usr/bin/env python3
"""Validate Dart syntax in the supported root Flutter application."""
from pathlib import Path
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parent.parent
dart = shutil.which("dart")
if not dart:
    sys.exit("No se encontro Dart en PATH.")
archivos = sorted([*ROOT.joinpath("lib").rglob("*.dart"),
                   *ROOT.joinpath("test").rglob("*.dart")])
resultado = subprocess.run([dart, "format", "--output=none", *map(str, archivos)],
                           cwd=ROOT, capture_output=True, text=True)
if resultado.returncode:
    print(resultado.stderr)
    sys.exit(resultado.returncode)
print(f"{len(archivos)} archivos Dart analizados sin errores de sintaxis.")
