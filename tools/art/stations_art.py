# Запуск: python3 stations_art.py tools/art/src UltimateDrones
# Генерує спрайти станцій (2x щільність, у грі шар зі scale 0.5), рюкзаків (1x) та іконок з вирізаних малюнків
import pickle, json, sys, os
import numpy as np
from PIL import Image
from scipy import ndimage
R = sys.argv[2]                      # тека UltimateDrones
import glob
cut = {os.path.basename(f)[:-4]: np.array(Image.open(f).convert('RGBA')) for f in glob.glob(os.path.join(sys.argv[1], '*.png'))}
TIER = [(90, 200, 255), (120, 240, 130), (255, 200, 80), (255, 90, 200)]

def down(src, w, h, contrast=1.15):
    """зменшити RGBA з усередненням по альфі, без ореолу, тверда альфа"""
    a = src[..., 3:].astype(float) / 255
    col = np.array(Image.fromarray((src[..., :3] * a).astype(np.uint8)).resize((w, h), Image.BOX)).astype(float)
    al = np.array(Image.fromarray(src[..., 3]).resize((w, h), Image.BOX)).astype(float)
    col = np.clip(col * 255 / np.maximum(al[..., None], 1), 0, 255)
    g = col.mean(2, keepdims=True); col = np.clip((col - g) * 1.2 + g, 0, 255)
    col = np.clip((col - 110) * contrast + 110, 0, 255)
    out = np.zeros((h, w, 4), np.uint8); out[..., :3] = col; out[..., 3] = (al > 120) * 255
    out[out[..., 3] == 0, :3] = 0
    return out

def fit(src, W, H, bottom=True):
    h0, w0 = src.shape[:2]; s = min(W / w0, H / h0)
    w, h = max(1, round(w0 * s)), max(1, round(h0 * s))
    t = np.zeros((H, W, 4), np.uint8); ox = (W - w) // 2; oy = H - h if bottom else (H - h) // 2
    t[oy:oy + h, ox:ox + w] = down(src, w, h); return t

def lamps(img, tier, y, cx, size):
    """tier+1 вогників кольору рівня з темною рамкою"""
    n = tier + 1; step = size + 1; x0 = cx - (n * step - 1) // 2
    for i in range(n):
        x = x0 + i * step
        img[y - 1:y + size + 1, x - 1:x + size + 1] = (20, 18, 24, 255)
    for i in range(n):
        x = x0 + i * step
        img[y:y + size, x:x + size] = (*TIER[tier], 255)

def save(img, path): Image.fromarray(img).save(path)

# ---- станції: (вирізка, тека, префікс, розмір 2x, рядок вогників від низу) ----
STATIONS = [('mine', 'objects/smartdrone', 'smartdronedock', 48, 68),
            ('combat', 'objects/smartcombat', 'smartcombatdock', 72, 66),
            ('logi', 'objects/smartlogistics', 'smartlogisticshub', 64, 56)]
for key, folder, pre, W, H in STATIONS:
    base = fit(cut[key], W, H)
    for t in range(4):
        sfx = '' if t == 0 else str(t + 1)
        img = base.copy(); lamps(img, t, H - 9, W // 2, 2)
        save(img, f'{R}/{folder}/{pre}{sfx}.png')
        ic = fit(cut[key], 16, 16); ic[13:16, 13:16] = (20, 18, 24, 255); ic[14:16, 14:16] = (*TIER[t], 255)
        save(ic, f'{R}/{folder}/{pre}{sfx}icon.png')
        # об'єкт: картинка 2x з масштабом 0.5, явні тайли замість spaceScan
        p = f'{R}/{folder}/{pre}{sfx}.object'
        d = json.load(open(p))
        wt, ht = (W // 2 + 7) // 8, (H // 2 + 7) // 8
        o = d['orientations'][0]
        # стиснення при виведенні на екран (не ?scalenearest: та директива викидає кожен другий піксель)
        o.pop('image', None)
        o['imageLayers'] = [{'image': f'{pre}{sfx}.png', 'transformation': [[0.5, 0, 0], [0, 0.5, 0], [0, 0, 1]], 'scale': 0.5}]
        o.pop('spaceScan', None)
        x0 = -(wt // 2)
        o['imagePosition'] = [x0 * 8 + (wt * 8 - W // 2) // 2, 0]   # по центру своїх тайлів
        o['spaces'] = [[x, y] for y in range(ht) for x in range(x0, x0 + wt)]
        d['inventoryIcon'] = f'{pre}{sfx}icon.png'
        json.dump(d, open(p, 'w'), indent=2, ensure_ascii=False)
        print(pre + sfx, 'image', (W, H), 'in-game px', (W // 2, H // 2), 'tiles', (wt, ht))

# ---- рюкзаки: спрайт на спині в кожному кадрі гравця (43x43) + іконки ----
PACKS = [('bmine', 'smartdronepack'), ('bcombat', 'smartcombatpack'), ('bcombo', 'smartcombopack'), ('bbuild', 'smartbuilderpack')]
PW, PH, RIGHT, TOP = 11, 14, 20, 16          # розмір рюкзака і де він на спині (правий край, верх)
for key, pre in PACKS:
    folder = f'{R}/items/armors/backitems/{pre}'
    fr = json.load(open(f'{folder}/default.frames'))
    cols, rows = fr['frameGrid']['dimensions']
    sprite = fit(cut[key], PW, PH)
    for t in range(4):
        sp = sprite.copy()
        sp[0:2, 0:2] = (*TIER[t], 255)                       # вогник рівня у верхньому куті
        sheet = np.zeros((rows * 43, cols * 43, 4), np.uint8)
        for r in range(rows):
            for c in range(cols):
                if fr['frameGrid']['names'][r][c] is None and c == 0: continue
                x = c * 43 + RIGHT - PW + 1; y = r * 43 + TOP
                reg = sheet[y:y + PH, x:x + PW]; m = sp[..., 3] > 0; reg[m] = sp[m]
        save(sheet, f'{folder}/back{t + 1}.png')
        ic = fit(cut[key], 16, 16); ic[13:16, 13:16] = (20, 18, 24, 255); ic[14:16, 14:16] = (*TIER[t], 255)
        save(ic, f'{folder}/icon{t + 1}.png')
print('done')
