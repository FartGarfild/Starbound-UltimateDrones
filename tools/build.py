#!/usr/bin/env python3
"""Збирає релізи в dist/:
  UltimateDrones-<версія>.zip     - англійською (основа, папка UltimateDrones/)
  UltimateDrones-<версія>-uk.zip  - те саме українською (тексти з tools/lang/uk.json)"""
import json, os, sys, zipfile
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, 'lang'))
import strings
ROOT = os.path.normpath(os.path.join(HERE, '..'))
MOD = os.path.join(ROOT, 'UltimateDrones')

def ukrainian(rel, data, table):
    t = table.get(rel.replace(os.sep, '/'))
    return strings.convert(data.decode('utf8'), rel, t).encode('utf8') if t else data

def build(suffix='', table=None):
    version = json.load(open(os.path.join(MOD, '_metadata')))['version']
    os.makedirs(os.path.join(ROOT, 'dist'), exist_ok=True)
    out = os.path.join(ROOT, 'dist', f'UltimateDrones-{version}{suffix}.zip')
    with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as z:
        for base, dirs, files in os.walk(MOD):
            dirs[:] = [d for d in dirs if d != '__pycache__']
            for f in files:
                full = os.path.join(base, f); data = open(full, 'rb').read()
                if table: data = ukrainian(os.path.relpath(full, MOD), data, table)
                z.writestr(zipfile.ZipInfo.from_file(full, os.path.relpath(full, ROOT)), data, zipfile.ZIP_DEFLATED)
    print(out)

if __name__ == '__main__':
    build()
    build('-uk', json.load(open(os.path.join(HERE, 'lang', 'uk.json'), encoding='utf8')))
