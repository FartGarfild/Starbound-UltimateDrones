# Перевірка масштабу: конфіг -> виклики animator; анімації мають групу "scale" на всіх частинах
import json, glob, re, os
from lupa import LuaRuntime
ROOT = os.path.join(os.path.dirname(__file__), '..', 'UltimateDrones')
cfg = json.loads(re.sub(r'//[^\n]*', '', open(os.path.join(ROOT, 'smartdrones.config')).read()))
ok = True
for a in glob.glob(os.path.join(ROOT, 'monsters/*/*.animation')):
    d = json.load(open(a))
    ok &= 'scale' in d.get('transformationGroups', {})
    ok &= all('scale' in p['properties'].get('transformationGroups', []) for p in d['animatedParts']['parts'].values())
res = {}
for val, mtype in [(0.5, 'smartminingdrone'), (1.0, 'smartcombatdrone'), (None, 'smartcargodrone'), (-3, 'smartlogisticsdrone')]:
    c = json.loads(json.dumps(cfg))
    c['spriteScale']['default'] = 0.75
    if val is None: del c['spriteScale'][mtype]
    else: c['spriteScale'][mtype] = val
    L = LuaRuntime()
    def conv(v):
        if isinstance(v, dict): return L.table_from({k: conv(x) for k, x in v.items()})
        if isinstance(v, list): return L.table_from([conv(x) for x in v])
        return v
    L.globals().CFG = conv(c)
    L.execute('''
      calls = {}
      root = { assetJson = function() return CFG end }
      animator = { resetTransformationGroup = function(g) calls[#calls+1] = "reset:" .. g end,
                   scaleTransformationGroup = function(g, s) calls[#calls+1] = "scale:" .. g .. ":" .. s[1] .. "," .. s[2] end }
    ''')
    L.execute(open(os.path.join(ROOT, 'scripts/smartdrone/spritescale.lua')).read())
    r = L.eval('SmartSpriteScale.apply("%s")' % mtype)
    calls = list(L.globals().calls.values())
    res[mtype] = (r, calls)
print(res)
ok &= res['smartminingdrone'] == (0.5, ['reset:scale', 'scale:scale:0.5,0.5'])
ok &= res['smartcombatdrone'] == (1, ['reset:scale'])
ok &= res['smartcargodrone'] == (0.75, ['reset:scale', 'scale:scale:0.75,0.75'])
ok &= res['smartlogisticsdrone'] == (1, ['reset:scale'])
print('УСЕ ГАРАЗД' if ok else 'FAIL')
