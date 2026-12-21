# Вікно «Будівництво» + інструмент будівника: справжні скрипти на імітованому API.
import os
MOD_ROOT = os.environ.get('MOD_ROOT') or os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'UltimateDrones'))
os.chdir(os.path.dirname(os.path.abspath(__file__)))
import json, re
from lupa import lua53
R = MOD_ROOT
pane = json.load(open(R + '/interface/scripted/smartdrones/build.config'))
remote = json.load(open(R + '/interface/scripted/smartdrones/remote.config'))
ok = True
def check(n, c):
    global ok; ok &= bool(c); print(('OK  ' if c else 'FAIL'), n)

L = lua53.LuaRuntime(unpack_returned_tuples=True)
L.execute(r'''
self = {}
TEXT, SLOTS, PROPS, MSGS, SWAP, INV, DISMISSED = {}, {}, {}, {}, nil, {}, false
local ITEMS = { cobblestonematerial = { materialId = 7, shortdescription = "Бруківка" },
  elderbrickmaterial = { materialId = 301, shortdescription = "Стародавня цегла" },
  ironbar = { shortdescription = "Залізний злиток" } }
local MATS = { cobblestone = 7, elderbricks = 301 }
root = { itemConfig = function(n) local c = ITEMS[n]; if not c then error("no item") end return { config = c } end,
  materialConfig = function(n) if MATS[n] then return { config = { materialId = MATS[n] } } end return nil end,
  assetJson = function(p) if p == "/smartdrones_materials.config" then return { elderbrickmaterial = "elderbricks" } end error("no") end }
widget = { setText = function(n, t) TEXT[n] = t end, setItemSlotItem = function(n, it) SLOTS[n] = it end }
player = { id = function() return 1 end,
  getProperty = function(k) return PROPS[k] end, setProperty = function(k, v) PROPS[k] = v end,
  swapSlotItem = function() return SWAP end,
  hasCountOfItem = function(it) return INV[it.name] or 0 end }
REPLY = nil
world = { sendEntityMessage = function(id, msg)
  MSGS[#MSGS + 1] = msg
  local r = REPLY
  return { finished = function() return true end, succeeded = function() return r ~= "fail" end, result = function() return r end }
end, distance = function(a, b) return { a[1] - b[1], a[2] - b[2] } end }
pane = { dismiss = function() DISMISSED = true end }
function require(p) local f = assert(io.open(MOD_ROOT .. p)); local s = f:read("a"); f:close(); assert(load(s, "@" .. p))() end
''')
G = L.globals()
G.MOD_ROOT = R
L.execute(open(R + '/interface/scripted/smartdrones/build_gui.lua').read())

def click(name, right=False):
    w = pane['gui'][name]
    G[w['rightClickCallback'] if right else w['callback']](name)
def text(n): return str(G.TEXT[n] or '')
def job(): return G.PROPS['smartdrones_build']

cbs = {w[k] for w in pane['gui'].values() for k in ('callback', 'rightClickCallback') if k in w}
check(f'усі колбеки є в скрипті й у scriptWidgetCallbacks ({len(cbs)})', all(G[c] is not None for c in cbs) and set(pane['scriptWidgetCallbacks']) >= cbs)
check('у пульті є кнопка «Будівництво», яка відкриває це вікно',
      remote['gui']['build']['callback'] == 'onBuild' and 'onBuild' in remote['scriptWidgetCallbacks']
      and 'build.config' in open(R + '/interface/scripted/smartdrones/remote_gui.lua').read())

# межі віджетів: усе в межах 220 x 218, кнопки не перекриваються
def rect(name, w):
    if 'position' not in w: return None
    x, y = w['position']
    if w['type'] == 'button':
        img = w['base'].split('/')[-1]
        return (x, y, x + {'wide.png': 80, 'mid.png': 68}.get(img, 14), y + 13)
    if w['type'] == 'itemslot': return (x, y, x + 18, y + 18)
    return None
rects = {n: rect(n, w) for n, w in pane['gui'].items() if rect(n, w)}
inside = all(0 <= r[0] and r[2] <= 220 and 0 <= r[1] and r[3] <= 220 for n, r in rects.items() if n != 'close')
over = [(a, b) for a in rects for b in rects if a < b and not (rects[a][2] <= rects[b][0] or rects[b][2] <= rects[a][0] or rects[a][3] <= rects[b][1] or rects[b][3] <= rects[a][1])]
check(f'кнопки/слоти в межах вікна й не перекриваються {over}', inside and not over)
rr = {n: rect(n, w) for n, w in remote['gui'].items() if rect(n, w)}
over2 = [(a, b) for a in rr for b in rr if a < b and not (rr[a][2] <= rr[b][0] or rr[b][2] <= rr[a][0] or rr[a][3] <= rr[b][1] or rr[b][3] <= rr[a][1])]
check(f'у пульті нижні кнопки не перекриваються {over2}', not over2 and all(r[2] <= 220 for r in rr.values()))

G.init()
check('без кутів: «нема» в обох кутах', text('corners').count('нема') == 2)
click('start')
check('«Будувати» без кутів — підказка поставити кути', 'кути' in text('status') and not (job() and job().active))

# інструмент будівника: ЛКМ/ПКМ
T = lua53.LuaRuntime(unpack_returned_tuples=True)
T.execute(r'''
self = {}
PROPS = {}
AIM = { 140.7, 100.2 }
LINES, SOUNDS, INTERACT = nil, 0, nil
activeItem = { setHoldingItem = function() end, ownerAimPosition = function() return { AIM[1], AIM[2] } end,
  interact = function(t, c) INTERACT = c end,
  setScriptedAnimationParameter = function(k, v) if k == "lineList" then LINES = v end end }
animator = { playSound = function() SOUNDS = SOUNDS + 1 end }
mcontroller = { position = function() return { 145, 101 } end }
player = { getProperty = function(k) return PROPS[k] end, setProperty = function(k, v) PROPS[k] = v end }
world = { distance = function(a, b) return { a[1] - b[1], a[2] - b[2] } end }
function require(p) local f = assert(io.open(MOD_ROOT .. p)); local s = f:read("a"); f:close(); assert(load(s, "@" .. p))() end
''')
TG = T.globals(); TG.MOD_ROOT = R
T.execute(open(R + '/items/active/smartbuildertool/smartbuildertool.lua').read())
TG.init()
TG.activate('primary', False)
TG.AIM = T.table_from([151.2, 107.9]); TG.activate('alt', False)
tj = TG.PROPS['smartdrones_build']
check(f'інструмент: ЛКМ кут 1 = (140,100), ПКМ кут 2 = (151,107)', list(tj.a.values()) == [140, 100] and list(tj.b.values()) == [151, 107] and tj.active == False)
TG.update(0.2, None, False)
n = len(list(TG.LINES.values()))
check(f'інструмент малює контур: приціл + 2 кути + прямокутник = 16 ліній ({n})', n == 16)
TG.activate('primary', True)
check('інструмент дворучний — інакше ПКМ іде в другу руку', json.load(open(R + '/items/active/smartbuildertool/smartbuildertool.activeitem'))['twoHanded'] is True)
check('Shift+ЛКМ відкриває вікно будівництва', 'build.config' in str(TG.INTERACT))
check('скрипт контуру існує й підключений до інструмента',
      os.path.exists(R + '/items/active/smartbuildertool/outline.lua')
      and json.load(open(R + '/items/active/smartbuildertool/smartbuildertool.activeitem'))['animationScripts'] == ['/items/active/smartbuildertool/outline.lua'])

# кути з інструмента потрапляють у вікно
G.PROPS['smartdrones_build'] = L.table_from({'a': L.table_from([140, 100]), 'b': L.table_from([151, 107]), 'active': False})
G.update(0.6)
check(f'вікно підхопило кути з інструмента: {text("corners")}', '140, 100' in text('corners') and '12 x 8' in text('corners'))

click('shape'); s1 = G.self.job.shape
click('shape'); s2 = G.self.job.shape
click('shape'); s3 = G.self.job.shape
check(f'фігура по колу: {s1} -> {s2} -> {s3}', (s1, s2, s3) == ('fill', 'frame', 'room'))
click('layers'); l1 = G.self.job.layers; click('layers'); l2 = G.self.job.layers; click('layers'); l3 = G.self.job.layers
check(f'шари по колу: {l1} -> {l2} -> {l3}; підпис «{text("layers")}»', (l1, l2, l3) == ('fg', 'bg', 'both') and text('layers') == 'Обидва шари')

G.SWAP = L.table_from({'name': 'ironbar', 'count': 5})
click('slot_fg')
check('не-блок у слот не ставиться', G.self.job.fgItem is None and 'не вміють' in text('status2'))
G.SWAP = L.table_from({'name': 'cobblestonematerial', 'count': 37})
click('slot_fg')
check('блок у слот: зберігається лише назва, предмет не забирається', G.self.job.fgItem == 'cobblestonematerial' and G.SWAP.count == 37)
G.SWAP = L.table_from({'name': 'elderbrickmaterial', 'count': 3})
click('slot_bg')
check('виняток із smartdrones_materials.config теж блок', G.self.job.bgItem == 'elderbrickmaterial')
G.INV = L.table_from({'cobblestonematerial': 10, 'elderbrickmaterial': 500})
G.update(0.6)
check(f'потреба блоків рахується: {text("need")}', 'Треба' in text('need') and '33' in text('need') and '96' in text('need') and '^red;10' in text('need'))

click('start')
j = job()
check('«Будувати» вмикає завдання', j.active == True and j.id == 1)
G.REPLY = 'fail'; G.self.statusTimer = 0; G.update(0.1); G.update(0.1)
check(f'без рюкзака-будівельника: «{text("status")}»', 'Одягни' in text('status'))
G.REPLY = L.table_from({'active': True, 'total': 129, 'placed': 50, 'skipped': 1, 'failed': 2, 'notblock': 0, 'far': 3, 'todo': 76, 'done': False,
                        'missing': L.table_from(['cobblestonematerial'])})
G.self.statusTimer = 0; G.update(0.1); G.update(0.1)
check(f'статус: «{text("status")}» / «{text("status2")}»', 'Поставлено 50/129' in text('status') and 'Бруківка' in text('status2')
      and 'Далеко: 3' in text('status2') and 'Не ставиться: 2' in text('status2') and max(len(re.sub(r'\^[^;]*;','',text(n))) for n in ('status','status2')) <= 55)
click('layers'); 
check('зміна режиму під час будівництва — нове планування (id+1)', job().id == 2 and job().active == True)
click('stop')
check('«Стоп» вимикає', job().active == False and 'Не будується' in text('status'))
click('door')
check('прохід вмикається/вимикається лише для кімнати', G.self.job.door == False)
click('clear')
check('«Скинути кути»', job().a is None and job().b is None)
click('close')
check('хрестик закриває', G.DISMISSED)
print('\nУСЕ ГАРАЗД' if ok else '\nЄ ПОМИЛКИ')
