#!/usr/bin/env python3
"""Збирає реліз: dist/SmartMiningDrones-<версія>.zip (папка мода, готова до mods/)."""
import json, os, zipfile
ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
MOD = os.path.join(ROOT, 'SmartMiningDrones')
version = json.load(open(os.path.join(MOD, '_metadata')))['version']
os.makedirs(os.path.join(ROOT, 'dist'), exist_ok=True)
out = os.path.join(ROOT, 'dist', f'SmartMiningDrones-{version}.zip')
with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as z:
    for base, _, files in os.walk(MOD):
        for f in files:
            full = os.path.join(base, f)
            z.write(full, os.path.relpath(full, ROOT))
print(out)
