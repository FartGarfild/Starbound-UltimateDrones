#!/usr/bin/env python3
# Ultimate Drones: recipe list for the Crafting Terminal.
#
# The game does not give mods a full recipe list, so this script builds one: it reads the game assets
# (packed.pak) and all mods (the mods folder and Steam Workshop), applies .recipe.patch files and writes
# a small separate mod, UltimateDrones_Recipes, with the list.
#
# How to run (Steam Deck / Linux), from this mod's folder:
#     python3 make_recipe_index.py
# Run it again after installing or removing mods.
#
# Options (if the game is not in the default place):
#     --starbound GAME_FOLDER    (the one with assets/ and mods/)
#     --workshop  FOLDER         (steamapps/workshop/content/211820)
#     --out       MOD_FOLDER     (where to write; default mods/UltimateDrones_Recipes)
# Needs only Python 3, nothing else to install.
import argparse
import copy
import glob
import json
import os
import re
import struct
import sys
import time

# ---------------------------------------------------------------- JSON with comments
def strip_comments(text):
    out, i, n = [], 0, len(text)
    in_str = False
    while i < n:
        c = text[i]
        if in_str:
            out.append(c)
            if c == '\\' and i + 1 < n:
                out.append(text[i + 1]); i += 2; continue
            if c == '"':
                in_str = False
            i += 1
            continue
        if c == '"':
            in_str = True; out.append(c); i += 1; continue
        if c == '/' and i + 1 < n and text[i + 1] == '/':
            j = text.find('\n', i)
            i = n if j < 0 else j
            continue
        if c == '/' and i + 1 < n and text[i + 1] == '*':
            j = text.find('*/', i + 2)
            i = n if j < 0 else j + 2
            continue
        out.append(c); i += 1
    return ''.join(out)


def parse_json(data):
    if isinstance(data, bytes):
        data = data.decode('utf-8', errors='replace')
    if data.startswith('\ufeff'):
        data = data[1:]
    text = strip_comments(data)
    try:
        return json.loads(text, strict=False)
    except ValueError:
        # trailing commas, which the game tolerates
        text = re.sub(r',(\s*[\]}])', r'\1', text)
        return json.loads(text, strict=False)

# ---------------------------------------------------------------- SBAsset6 (.pak)
class Pak:
    def __init__(self, path):
        self.path = path
        self.f = open(path, 'rb')
        if self.f.read(8) != b'SBAsset6':
            raise ValueError('not SBAsset6: ' + path)
        (index_off,) = struct.unpack('>Q', self.f.read(8))
        self.f.seek(index_off)
        if self.f.read(5) != b'INDEX':
            raise ValueError('broken index: ' + path)
        self.meta = {}
        for _ in range(self.vlq()):
            k = self.string()
            self.meta[k] = self.json()
        self.files = {}
        for _ in range(self.vlq()):
            p = self.string()
            off, ln = struct.unpack('>QQ', self.f.read(16))
            self.files[p] = (off, ln)

    def vlq(self):
        v = 0
        while True:
            b = self.f.read(1)[0]
            v = (v << 7) | (b & 0x7f)
            if not b & 0x80:
                return v

    def svlq(self):
        v = self.vlq()
        return -(v >> 1) - 1 if v & 1 else v >> 1

    def string(self):
        return self.f.read(self.vlq()).decode('utf-8', errors='replace')

    def json(self):
        t = self.f.read(1)[0]
        if t == 1: return None
        if t == 2: return struct.unpack('>d', self.f.read(8))[0]
        if t == 3: return self.f.read(1)[0] != 0
        if t == 4: return self.svlq()
        if t == 5: return self.string()
        if t == 6: return [self.json() for _ in range(self.vlq())]
        if t == 7:
            d = {}
            for _ in range(self.vlq()):
                k = self.string(); d[k] = self.json()
            return d
        raise ValueError('unknown JSON type %d in %s' % (t, self.path))

    def names(self):
        return self.files.keys()

    def read(self, p):
        off, ln = self.files[p]
        self.f.seek(off)
        return self.f.read(ln)


class Folder:
    def __init__(self, path):
        self.path = path
        self.meta = {}
        for mf in ('_metadata', '.metadata'):
            mp = os.path.join(path, mf)
            if os.path.isfile(mp):
                try:
                    self.meta = parse_json(open(mp, 'rb').read())
                except Exception:
                    pass
        self.files = {}
        for root, _, files in os.walk(path):
            for fn in files:
                full = os.path.join(root, fn)
                rel = '/' + os.path.relpath(full, path).replace(os.sep, '/')
                self.files[rel] = full

    def names(self):
        return self.files.keys()

    def read(self, p):
        return open(self.files[p], 'rb').read()

# ---------------------------------------------------------------- JSON Patch (as in Starbound)
class PatchFail(Exception):
    pass


def _pointer(path):
    if path == '':
        return []
    return [p.replace('~1', '/').replace('~0', '~') for p in path.split('/')[1:]]


def _get(doc, parts):
    cur = doc
    for p in parts:
        if isinstance(cur, list):
            cur = cur[int(p)]
        elif isinstance(cur, dict):
            cur = cur[p]
        else:
            raise KeyError(p)
    return cur


def _apply_op(doc, op):
    kind = op.get('op')
    parts = _pointer(op.get('path', ''))
    if kind == 'test':
        try:
            val = _get(doc, parts)
            exists = True
        except (KeyError, IndexError, ValueError, TypeError):
            exists, val = False, None
        ok = exists if 'value' not in op else (exists and val == op['value'])
        if op.get('inverse'):
            ok = not ok
        if not ok:
            raise PatchFail()
        return doc
    if not parts:
        if kind in ('add', 'replace'):
            return copy.deepcopy(op['value'])
        raise PatchFail()
    parent = _get(doc, parts[:-1])
    key = parts[-1]
    if kind in ('add', 'replace', 'copy', 'move'):
        if kind == 'copy':
            value = copy.deepcopy(_get(doc, _pointer(op['from'])))
        elif kind == 'move':
            fparts = _pointer(op['from'])
            fparent = _get(doc, fparts[:-1])
            value = fparent.pop(int(fparts[-1])) if isinstance(fparent, list) else fparent.pop(fparts[-1])
        else:
            value = copy.deepcopy(op['value'])
        if isinstance(parent, list):
            if key == '-':
                parent.append(value)
            elif kind == 'replace':
                parent[int(key)] = value
            else:
                parent.insert(int(key), value)
        else:
            if kind == 'replace' and key not in parent:
                raise PatchFail()
            parent[key] = value
        return doc
    if kind == 'remove':
        if isinstance(parent, list):
            parent.pop(int(key))
        else:
            del parent[key]
        return doc
    raise PatchFail()


def apply_patch(doc, patch):
    if not isinstance(patch, list) or not patch:
        return doc
    sets = patch if all(isinstance(x, list) for x in patch) else [patch]
    for s in sets:
        trial = copy.deepcopy(doc)
        try:
            for op in s:
                trial = _apply_op(trial, op)
            doc = trial
        except (PatchFail, KeyError, IndexError, ValueError, TypeError):
            if len(sets) == 1:
                return doc
    return doc

# ---------------------------------------------------------------- sources
def find_sources(starbound, workshop):
    srcs = []
    base = os.path.join(starbound, 'assets', 'packed.pak')
    if os.path.isfile(base):
        srcs.append(base)
    mods = os.path.join(starbound, 'mods')
    if os.path.isdir(mods):
        for e in sorted(os.listdir(mods)):
            full = os.path.join(mods, e)
            if e == 'UltimateDrones_Recipes':
                continue
            if e.endswith('.pak') or (os.path.isdir(full) and not e.startswith('.')):
                srcs.append(full)
    if workshop and os.path.isdir(workshop):
        for e in sorted(os.listdir(workshop)):
            d = os.path.join(workshop, e)
            if os.path.isdir(d):
                paks = sorted(glob.glob(os.path.join(d, '*.pak')))
                srcs.extend(paks if paks else [d])
    return srcs


def open_source(path):
    return Pak(path) if path.endswith('.pak') else Folder(path)


def default_paths():
    here = os.path.dirname(os.path.abspath(__file__))
    cands = []
    # the script is in mods/UltimateDrones -> the game is two levels up
    cands.append(os.path.normpath(os.path.join(here, '..', '..')))
    home = os.path.expanduser('~')
    for steam in (os.path.join(home, '.local/share/Steam'), os.path.join(home, '.steam/steam'),
                  r'C:\Program Files (x86)\Steam', r'C:\Program Files\Steam'):
        cands.append(os.path.join(steam, 'steamapps', 'common', 'Starbound'))
    for c in cands:
        if os.path.isfile(os.path.join(c, 'assets', 'packed.pak')):
            ws = os.path.normpath(os.path.join(c, '..', '..', 'workshop', 'content', '211820'))
            return c, ws
    return None, None


def build(starbound, workshop, out, quiet=False):
    def say(*a):
        if not quiet:
            print(*a)
    paths = find_sources(starbound, workshop)
    if not paths:
        raise SystemExit('Game assets not found. Use --starbound GAME_FOLDER')
    sources = []
    for p in paths:
        try:
            s = open_source(p)
        except Exception as e:
            say('  skipping', p, '-', e)
            continue
        name = (s.meta or {}).get('name') or os.path.basename(p.rstrip('/\\'))
        prio = (s.meta or {}).get('priority', 0)
        try:
            prio = float(prio)
        except (TypeError, ValueError):
            prio = 0
        is_base = p.endswith(os.path.join('assets', 'packed.pak'))
        sources.append((0 if is_base else 1, prio, len(sources), name, s))
    sources.sort(key=lambda x: (x[0], x[1], x[2]))
    say('Sources: %d' % len(sources))
    files, patches, bad = {}, {}, 0
    for _, _, _, name, s in sources:
        n_rec = 0
        for p in s.names():
            low = p.lower()
            if low.endswith('.recipe'):
                try:
                    files[low] = parse_json(s.read(p)); n_rec += 1
                except Exception:
                    bad += 1
            elif low.endswith('.recipe.patch'):
                try:
                    patches.setdefault(low[:-len('.patch')], []).append(parse_json(s.read(p)))
                except Exception:
                    bad += 1
        if n_rec:
            say('  %-40s recipes: %d' % (name[:40], n_rec))
    recipes = []
    for path, doc in files.items():
        for patch in patches.get(path, []):
            doc = apply_patch(doc, patch)
        r = normalize(doc)
        if r:
            recipes.append(r)
        else:
            bad += 1
    recipes.sort(key=lambda r: (r['o'], r['g']))
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, '_metadata'), 'w', encoding='utf-8') as f:
        json.dump({'name': 'UltimateDrones_Recipes', 'friendlyName': 'Ultimate Drones - recipe list',
                   'author': 'make_recipe_index.py', 'priority': 9999,
                   'description': 'Generated recipe list for the Ultimate Drones crafting terminal.'}, f, indent=1)
    with open(os.path.join(out, 'smartdrones_recipes.json'), 'w', encoding='utf-8') as f:
        json.dump({'version': 1, 'generated': int(time.time()),
                   'sources': [x[3] for x in sources], 'recipes': recipes}, f, ensure_ascii=False, separators=(',', ':'))
    say('Done: %d recipes -> %s%s' % (len(recipes), out, ('  (unreadable files: %d)' % bad) if bad else ''))
    return recipes


def _item(entry):
    if isinstance(entry, str):
        return entry, 1, None
    if isinstance(entry, list) and entry:
        return str(entry[0]), int(entry[1]) if len(entry) > 1 else 1, None
    if isinstance(entry, dict):
        name = entry.get('item') or entry.get('name')
        if not name:
            return None
        return str(name), int(entry.get('count', 1) or 1), entry.get('parameters') or None
    return None


def normalize(doc):
    if not isinstance(doc, dict):
        return None
    out = _item(doc.get('output'))
    if not out:
        return None
    ins = []
    for e in doc.get('input') or []:
        it = _item(e)
        if it:
            ins.append([it[0], it[1]])
    r = {'o': out[0], 'c': out[1], 'i': ins, 'g': sorted(set(doc.get('groups') or []))}
    if out[2]:
        r['p'] = out[2]
    cur = doc.get('currencyInputs')
    if isinstance(cur, dict) and cur:
        r['m'] = {k: int(v) for k, v in cur.items()}
    return r


def main():
    ap = argparse.ArgumentParser(description='Recipe list for the Ultimate Drones Crafting Terminal')
    ap.add_argument('--starbound')
    ap.add_argument('--workshop')
    ap.add_argument('--out')
    a = ap.parse_args()
    sb, ws = (a.starbound, a.workshop)
    if not sb:
        sb, ws2 = default_paths()
        ws = ws or ws2
        if not sb:
            raise SystemExit('Game not found. Use --starbound GAME_FOLDER (the one with assets/ and mods/)')
    elif not ws:
        ws = os.path.normpath(os.path.join(sb, '..', '..', 'workshop', 'content', '211820'))
    out = a.out or os.path.join(sb, 'mods', 'UltimateDrones_Recipes')
    print('Game:', sb)
    print('Workshop:', ws if ws and os.path.isdir(ws) else '(none)')
    build(sb, ws, out)
    print('Restart the game so the terminal can see the list.')


if __name__ == '__main__':
    main()
