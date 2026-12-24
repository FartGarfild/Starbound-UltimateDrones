# Запуск: python3 tools/art/terminals_art.py tools/art/src_terminal UltimateDrones
# Термінали з малюнків 48x48 (у грі шар зі scale 0.5 -> 24x24 = 3x3 тайли; НЕ ?scalenearest - та директива викидає кожен другий піксель). Пікселі автора не змінюються.
#   <name>.png          - стіна: малюнок як є;  <name>lit.png - те саме без пікселів, що світяться
#   <name>floor*.png    - підлога: малюнок опущено, щоб клавіатура стояла на землі
import sys, json
import numpy as np
from PIL import Image
SRC, R = sys.argv[1], sys.argv[2]
OUT = R + '/objects/smartterminal/'
# стиснення при виведенні на екран; transformation головніша, scale - запасний ключ
HALF = {"transformation": [[0.5, 0, 0], [0, 0.5, 0], [0, 0, 1]], "scale": 0.5}

def screen_box(a):
    """внутрішність екрана = рамка чорних пікселів"""
    ys, xs = np.where((a[..., 3] > 0) & (a[..., :3].sum(2) == 0))
    return xs.min(), ys.min(), xs.max() + 1, ys.max() + 1

def icon(a, box):
    """іконка 16x16, складена вручну: дрібні деталі 48x48 при зменшенні зникають"""
    ic = np.zeros((16, 16, 4), np.uint8)
    frame = tuple(a[box[1] - 1, box[0] - 1])
    ic[1:11, 1:15] = frame; ic[2:10, 2:14] = (0, 0, 0, 255)
    ic[12:15, 1:12] = frame
    ic[13, 2:11:2] = (140, 140, 140, 255)
    return ic

for name in ('smartterminal', 'smartcraftterminal'):
    a = np.array(Image.open(f'{SRC}/{name}.png').convert('RGBA'))
    assert a.shape == (48, 48, 4)
    x0, y0, x1, y1 = box = screen_box(a)
    glow = np.zeros((48, 48), bool)
    glow[y0:y1, x0:x1] = a[y0:y1, x0:x1, :3].sum(2) > 0
    r, g, b = (a[..., i].astype(int) for i in range(3))
    glow |= (a[..., 3] > 0) & (g - b > 80)                      # лампочки клавіатури
    bottom = np.where(a[..., 3] > 0)[0].max()
    for sfx, sh in (('', 0), ('floor', 47 - bottom)):
        img = np.roll(a, sh, 0); gl = np.roll(glow, sh, 0)
        lit = img.copy(); lit[gl] = 0
        Image.fromarray(img).save(f'{OUT}{name}{sfx}.png')
        Image.fromarray(lit).save(f'{OUT}{name}{sfx}lit.png')
    ic = icon(a, box); GREEN = (105, 190, 48, 255)
    if name == 'smartterminal':
        ic[13, 12 - 2] = GREEN
        for y, w in ((3, 8), (5, 5), (7, 7)): ic[y, 3:3 + w] = GREEN
    else:
        C = (155, 173, 183, 255); B = (91, 110, 225, 255)
        ic[5:9, 2:6] = C; ic[6:8, 3:5] = (0, 0, 0, 255)          # куб: передня грань
        ic[3, 5:9] = C; ic[3:7, 8] = C                           # задня грань
        for y, x in ((4, 4), (4, 7), (7, 7)): ic[y, x] = C       # ребра
        ic[3:9, 10:13] = B; ic[4:8, 11] = GREEN
        ic[12:15, 13:16] = (89, 86, 82, 255); ic[13, 14] = C       # принтер
    Image.fromarray(ic).save(f'{OUT}{name}icon.png')
    p = f'{OUT}{name}.object'; d = json.load(open(p))
    def orient(sfx, anchor):
        return {"imageLayers": [
                    {"image": f"{name}{sfx}.png", "fullbright": True, **HALF},
                    {"image": f"{name}{sfx}lit.png", **HALF}],
                "imagePosition": [-8, 0],
                "spaces": [[x, y] for y in range(3) for x in (-1, 0, 1)],
                "anchors": [anchor]}
    d['orientations'] = [orient('floor', 'bottom'), orient('', 'background')]
    json.dump(d, open(p, 'w'), indent=2, ensure_ascii=False)
    print(name, 'screen', tuple(map(int, box)), 'glow px', int(glow.sum()), 'floor shift', int(47 - bottom))
