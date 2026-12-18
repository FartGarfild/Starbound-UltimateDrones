import os
MOD_ROOT = os.environ.get('MOD_ROOT') or os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'SmartMiningDrones'))
os.chdir(os.path.dirname(os.path.abspath(__file__)))
import json, re
from lupa import lua53
R=MOD_ROOT
C=json.loads(re.sub(r'//[^\n]*','',open(R+'/smartdrones.config').read()))
pane=json.load(open(R+'/interface/scripted/smartdrones/remote.config'))
L=lua53.LuaRuntime(unpack_returned_tuples=True)
L.globals().ASSET=L.table_from(C, recursive=True)
L.execute('''
self = {}
TEXT, PROPS, SENT, DISMISSED = {}, {}, {}, false
root = { assetJson = function() return ASSET end }
widget = { setText = function(n, t) TEXT[n] = t end }
player = { id = function() return 1 end,
  getProperty = function(k) return PROPS[k] end,
  setProperty = function(k, v) PROPS[k] = v end }
world = {
  entityPosition = function() return {100, 100} end,
  objectQuery = function(pos, r, opt) if opt.name == "smartdronedock2" then return {501, 502} elseif opt.name == "smartcombatdock" then return {601} end return {} end,
  sendEntityMessage = function(id, msg, data) SENT[#SENT+1] = {id = id, msg = msg, data = data} end }
pane = { dismiss = function() DISMISSED = true end }
''')
L.execute(open(R+'/interface/scripted/smartdrones/remote_gui.lua').read())
G=L.globals()
def data(name): return L.table_from(pane['gui'][name]['data'])
def click(name):
    cb=pane['gui'][name]['callback']; G[cb](name, data(name) if 'data' in pane['gui'][name] else None)
def prop(sec,f):
    p=G.PROPS['smartdrones_settings']; return p[sec][f] if p and p[sec] else None
ok=True
def check(n,c):
    global ok; ok&=bool(c); print(('OK  ' if c else 'FAIL'), n)
cbs={w['callback'] for w in pane['gui'].values() if 'callback' in w}
check(f'усі колбеки кнопок є в скрипті і в scriptWidgetCallbacks: {sorted(cbs)}', all(G[c] is not None for c in cbs) and set(pane['scriptWidgetCallbacks'])>=cbs)
G.init()
check('на старті всі 8 значень показують "файл"', all('файл' in str(G.TEXT[f'val_{s}_{f}']) for s in ['pack','dock'] for f in ['flySpeed','workRadius','drillTime','perLevel']))
click('inc_pack_flySpeed'); check(f'перше "+" ставить старт 18 -> {prop("pack","flySpeed")}', prop('pack','flySpeed')==18 and G.TEXT['val_pack_flySpeed']=='18')
click('inc_pack_flySpeed'); click('inc_pack_flySpeed'); check('ще двічі "+" -> 20', prop('pack','flySpeed')==20)
click('dec_pack_flySpeed'); check('"-" -> 19', prop('pack','flySpeed')==19)
for _ in range(100): click('inc_pack_flySpeed')
check(f'упирається в максимум 60 -> {prop("pack","flySpeed")}', prop('pack','flySpeed')==60)
click('inc_pack_drillTime')
for _ in range(7): click('dec_pack_drillTime')
check(f'буріння 2.0 - 7×0.1 = 1.3 без похибки -> {prop("pack","drillTime")} / "{G.TEXT["val_pack_drillTime"]}"', prop('pack','drillTime')==1.3 and G.TEXT['val_pack_drillTime']=='1.3 с')
for _ in range(50): click('dec_pack_drillTime')
check(f'мінімум буріння 0.2 -> {prop("pack","drillTime")}', prop('pack','drillTime')==0.2)
click('inc_dock_workRadius'); click('inc_dock_workRadius'); check(f'станції: радіус старт 300, далі +50 -> {prop("dock","workRadius")}', prop('dock','workRadius')==350)
check('рюкзаки й станції незалежні (радіус рюкзака лишився "файл")', prop('pack','workRadius') is None and 'файл' in G.TEXT['val_pack_workRadius'])
last=[m for m in G.SENT.values()][-3:]
check(f'збереження надсилає станціям поруч: {[ (m["id"], m["msg"]) for m in last]}', {m['id'] for m in last}=={501,502,601} and all(m['msg']=='smartDrone_applySettings' and m['data']['workRadius']==350 for m in last))
check('станціям іде лише розділ станцій (без швидкості рюкзака)', all(m['data']['flySpeed'] is None for m in last))
click('rst_pack_flySpeed'); check('скидання одного параметра -> "файл"', prop('pack','flySpeed') is None and 'файл' in G.TEXT['val_pack_flySpeed'])
check('інші параметри після скидання одного не змінились', prop('pack','drillTime')==0.2 and prop('dock','workRadius')==350)
G.init(); check('повторне відкриття вікна читає збережене з персонажа', G.TEXT['val_dock_workRadius']=='350' and G.TEXT['val_pack_drillTime']=='0.2 с')
click('resetAll'); check('"Скинути все" -> усе "файл"', all('файл' in str(G.TEXT[f'val_{s}_{f}']) for s in ['pack','dock'] for f in ['flySpeed','workRadius','drillTime','perLevel']))
click('close'); check('хрестик закриває вікно', G.DISMISSED)
print('\nУСЕ ГАРАЗД' if ok else '\nЄ ПОМИЛКИ')
