"""Пошук текстів у файлах мода: рядкові літерали (не в коментарях) і коментарі конфігів."""
import re, os
CYR = re.compile('[А-Яа-яІіЇїЄєҐґ]')
STR = re.compile(r'"((?:[^"\\]|\\.)*)"|\'((?:[^\'\\]|\\.)*)\'')
CONFIG_WITH_COMMENTS = ('smartdrones.config', 'smartdrones_materials.config')

def files(root):
    for base, _, fs in os.walk(root):
        for f in sorted(fs):
            if not f.endswith(('.png', '.ogg', '.pyc', '.zip')): yield os.path.join(base, f)

def spans(line, name):
    """[(початок, кінець)] текстів у рядку файла"""
    mark = '--' if name.endswith('.lua') else '#' if name.endswith('.py') else '//'
    out, i = [], 0
    while i < len(line):
        if line.startswith(mark, i):
            if os.path.basename(name) in CONFIG_WITH_COMMENTS:
                s = i + len(mark)
                while s < len(line) and line[s] == ' ': s += 1
                out.append((s, len(line)))
            break
        if line[i] in '"\'':
            m = STR.match(line, i)
            if m:
                out.append((m.start() + 1, m.end() - 1)); i = m.end(); continue
        i += 1
    return out

def convert(text, name, table, missing=None):
    res = []
    for line in text.split('\n'):
        for a, b in reversed(spans(line, name)):
            t = line[a:b]
            if t in table: line = line[:a] + table[t] + line[b:]
            elif missing is not None and CYR.search(t): missing.append(t)
        res.append(line)
    return '\n'.join(res)
