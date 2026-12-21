# Пакувальник SBAsset6 для тестів генератора рецептів (той самий формат, що й у грі)
import struct, os
def vlq(n):
    out = [n & 0x7f]; n >>= 7
    while n: out.append((n & 0x7f) | 0x80); n >>= 7
    return bytes(reversed(out))
def svlq(n): return vlq((n << 1) if n >= 0 else ((-n - 1) << 1) | 1)
def s(x): b = x.encode('utf-8'); return vlq(len(b)) + b
def j(v):
    if v is None: return b'\x01'
    if isinstance(v, bool): return b'\x03' + (b'\x01' if v else b'\x00')
    if isinstance(v, int): return b'\x04' + svlq(v)
    if isinstance(v, float): return b'\x02' + struct.pack('>d', v)
    if isinstance(v, str): return b'\x05' + s(v)
    if isinstance(v, list): return b'\x06' + vlq(len(v)) + b''.join(j(x) for x in v)
    if isinstance(v, dict): return b'\x07' + vlq(len(v)) + b''.join(s(k) + j(x) for k, x in v.items())
    raise TypeError(v)
def pack(out, files, meta):
    """files: {'/path': bytes}"""
    body = b''; idx = []
    off = 16
    for p, data in files.items():
        idx.append((p, off, len(data))); body += data; off += len(data)
    index = b'INDEX' + vlq(len(meta)) + b''.join(s(k) + j(v) for k, v in meta.items())
    index += vlq(len(idx)) + b''.join(s(p) + struct.pack('>QQ', o, l) for p, o, l in idx)
    with open(out, 'wb') as f:
        f.write(b'SBAsset6' + struct.pack('>Q', 16 + len(body)) + body + index)
