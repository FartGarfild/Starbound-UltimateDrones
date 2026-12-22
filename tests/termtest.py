# Термінал складу: справжні скрипти термінала (об'єкт + вікно) на імітованому світі зі скринями
import os, json, re
MOD_ROOT = os.environ.get('MOD_ROOT') or os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'UltimateDrones'))
os.chdir(os.path.dirname(os.path.abspath(__file__)))
from lupa import lua53
R = MOD_ROOT
ok = True
def check(n, c):
    global ok; ok &= bool(c); print(('OK  ' if c else 'FAIL'), n)
CFG = json.loads(re.sub(r'//[^\n]*', '', open(R + '/smartdrones.config').read()))
pane = json.load(open(R + '/interface/smartdrones/terminal.config'))
L = lua53.LuaRuntime(unpack_returned_tuples=True)
G = L.globals()
G.MOD_ROOT = R
G.CFG = L.table_from(CFG, recursive=True)
L.execute(r'''
-- ---- світ: об'єкти зі скринями ----
ENT = {}
function addObj(id, name, pos, size)
  ENT[id] = { id = id, name = name, pos = pos, size = size, slots = {}, handlers = {} }
  return ENT[id]
end
MAXSTACK = { coalore = 1000, ironore = 1000, copperore = 1000, dirtmaterial = 1000, sword = 1, glowpaint = 1000 }
CATS = { coalore = "rawMaterial", ironore = "rawMaterial", copperore = "rawMaterial", dirtmaterial = "block", sword = "sword", glowpaint = "other" }
local function cp(v) if type(v) ~= "table" then return v end local r = {} for k, x in pairs(v) do r[k] = cp(x) end return r end
local function same(a, b)
  if a.name ~= b.name then return false end
  local pa, pb = a.parameters, b.parameters
  local ea = pa == nil or next(pa) == nil
  local eb = pb == nil or next(pb) == nil
  if ea and eb then return true end
  if ea ~= eb then return false end
  return sb.printJson(pa) == sb.printJson(pb)
end
local function encode(v)
  if type(v) ~= "table" then return tostring(v) end
  local ks = {} for k in pairs(v) do ks[#ks + 1] = tostring(k) end table.sort(ks)
  local o = {} for _, k in ipairs(ks) do o[#o + 1] = k .. "=" .. encode(v[k] ~= nil and v[k] or v[tonumber(k)]) end
  return "{" .. table.concat(o, ",") .. "}"
end
sb = { printJson = function(v) return encode(v) end, logInfo = function() end, logWarn = function() end }
local function addItems(e, item)
  local left = item.count
  local ms = MAXSTACK[item.name] or 1000
  for s = 0, e.size - 1 do
    local it = e.slots[s]
    if left > 0 and it and same(it, item) and it.count < ms then
      local n = math.min(ms - it.count, left); it.count = it.count + n; left = left - n
    end
  end
  for s = 0, e.size - 1 do
    if left > 0 and not e.slots[s] then
      local n = math.min(ms, left); local it = cp(item); it.count = n; e.slots[s] = it; left = left - n
    end
  end
  if left > 0 then local r = cp(item); r.count = left; return r end
  return nil
end
CALLS = 0
world = {
  entityPosition = function(id) local e = ENT[id]; return e and { e.pos[1], e.pos[2] } end,
  entityName = function(id) return ENT[id] and ENT[id].name end,
  entityExists = function(id) return ENT[id] ~= nil end,
  distance = function(a, b) return { a[1] - b[1], a[2] - b[2] } end,
  loadRegion = function() return true end,
  objectQuery = function(p, r, opt)
    local out = {}
    for id, e in pairs(ENT) do
      local d = math.sqrt((e.pos[1] - p[1])^2 + (e.pos[2] - p[2])^2)
      if d <= r and (not opt or not opt.name or opt.name == e.name) then out[#out + 1] = id end
    end
    table.sort(out); return out
  end,
  objectSpaces = function(id) return { { 0, 0 } } end,
  containerSize = function(id) local e = ENT[id]; return e and e.size or nil end,
  containerItems = function(id) local e = ENT[id]; if not e or not e.size then return nil end
    local o = {} for s = 0, e.size - 1 do if e.slots[s] then o[#o + 1] = cp(e.slots[s]) end end return o end,
  containerItemAt = function(id, s) local e = ENT[id]; return e and e.slots[s] and cp(e.slots[s]) or nil end,
  containerTakeAt = function(id, s) local e = ENT[id]; local it = e.slots[s]; e.slots[s] = nil; return it end,
  containerTakeNumItemsAt = function(id, s, n) local e = ENT[id]; local it = e.slots[s]; if not it then return nil end
    local k = math.min(n, it.count); local r = cp(it); r.count = k; it.count = it.count - k
    if it.count <= 0 then e.slots[s] = nil end return r end,
  containerAddItems = function(id, item) CALLS = CALLS + 1; return addItems(ENT[id], item) end,
  containerPutItemsAt = function(id, item, s) local e = ENT[id]; e.slots[s] = cp(item); return nil end,
  containerItemsCanFit = function(id, item) local e = ENT[id]; local free = 0
    for s = 0, e.size - 1 do if not e.slots[s] then free = free + 1000 end end return free end,
}
PENDING = {}
function world.sendEntityMessage(id, msg, ...)
  local args = { ... }
  local pr = { done = false }
  function pr:finished() return self.done end
  function pr:succeeded() return self.ok end
  function pr:result() return self.res end
  PENDING[#PENDING + 1] = function()
    local e = ENT[id]; local h = e and e.handlers[msg]
    if h then pr.ok = true; pr.res = h(msg, false, table.unpack(args)) else pr.ok = false end
    pr.done = true
  end
  return pr
end
function flush() local p = PENDING; PENDING = {}; for _, f in ipairs(p) do f() end end
root = { assetJson = function(p) return CFG end,
  itemConfig = function(n) local name = type(n) == "table" and n.name or n
    return { config = { shortdescription = ({ coalore = "Вугілля", ironore = "Залізна руда", copperore = "Мідна руда", dirtmaterial = "Земля", sword = "Меч", glowpaint = "Фарба" })[name] or name, category = CATS[name], maxStack = MAXSTACK[name] } } end }
function loadInto(path, env)
  local f = assert(io.open(MOD_ROOT .. path)); local s = f:read("a"); f:close()
  assert(load(s, "@" .. path, "t", env))()
end
function newEnv(e)
  local env = setmetatable({}, { __index = _G })
  env.self = {}
  env.require = function(p) env.__r = env.__r or {} if not env.__r[p] then env.__r[p] = true loadInto(p, env) end end
  env.message = { setHandler = function(n, f) e.handlers[n] = f end }
  env.storage = {}
  env.entity = { id = function() return e.id end, position = function() return { e.pos[1], e.pos[2] } end }
  return env
end
''')
L.execute(r'''
HUB = addObj(10, "smartlogisticshub", { 100, 100 }, 16)
MK1 = addObj(20, "smartlogisticsmarker", { 120, 100 }, nil)
C1 = addObj(21, "woodenchest", { 121, 100 }, 16)      -- скриня з вугіллям
MK2 = addObj(30, "smartlogisticsmarker", { 80, 100 }, nil)
C2 = addObj(31, "woodenchest", { 81, 100 }, 16)       -- скриня з рудами
FAR = addObj(40, "woodenchest", { 300, 100 }, 16)     -- не в мережі
TERM = addObj(50, "smartterminal", { 110, 100 }, 8)
HUB.slots[0] = { name = "coalore", count = 300 }
C1.slots[0] = { name = "coalore", count = 1000 }; C1.slots[1] = { name = "coalore", count = 500 }
C2.slots[0] = { name = "ironore", count = 700 }; C2.slots[1] = { name = "sword", count = 1, parameters = { level = 3 } }
C2.slots[2] = { name = "sword", count = 1, parameters = { level = 5 } }
FAR.slots[0] = { name = "copperore", count = 99 }
TENV = newEnv(TERM)
loadInto("/objects/smartterminal/smartterminal.lua", TENV)
TENV.init()
-- вікно
INV = { coalore = 250, ironore = 40, dirtmaterial = 300, glowpaint = 7 }
GIVEN = {}
SWAP = nil
TEXT, SLOTS = {}, {}
UENV = setmetatable({}, { __index = _G })
UENV.self = {}
UENV.pane = { containerEntityId = function() return 50 end, dismiss = function() end }
UENV.widget = { setText = function(n, t) TEXT[n] = t end, setItemSlotItem = function(n, it) SLOTS[n] = it end, getText = function(n) return SEARCH or "" end }
UENV.player = { swapSlotItem = function() return SWAP end, setSwapSlotItem = function(it) SWAP = it end,
  giveItem = function(it) GIVEN[#GIVEN + 1] = it; INV[it.name] = (INV[it.name] or 0) + it.count end,
  hasCountOfItem = function(it) return INV[it.name] or 0 end,
  consumeItem = function(it) local n = INV[it.name] or 0 if n >= it.count then INV[it.name] = n - it.count return it end return nil end }
loadInto("/interface/smartdrones/terminal_ui.lua", UENV)
UENV.init()
function tick(n) for _ = 1, (n or 1) do UENV.update(0.2); flush(); TENV.update(0.2) end end
function total(name) local s = 0 for _, e in pairs(ENT) do if e.size and e.id ~= 40 then for _, it in pairs(e.slots) do if it.name == name then s = s + it.count end end end end return s end
''')
G.tick(6)
def num(s):
    s = str(s or '')
    if s.endswith('k'): return int(round(float(s[:-1]) * 1000))
    if s.endswith('M'): return int(round(float(s[:-1]) * 1000000))
    return int(s) if s else 0
def slots():
    out = []
    for i in range(54):
        it = G.SLOTS['i%d' % i]
        if it: out.append((it.name, num(G.TEXT['c%d' % i])))
    return out
s = slots()
check(f'мережа: сховище станції + 2 скрині «Куди» = {G.TEXT["net"]}', 'скринь: 3' in str(G.TEXT['net']))
check(f'спільний список, сортування за назвою: {s}', s[:2] == [('coalore', 1800), ('ironore', 700)] and ('copperore', 99) not in s)
check('мечі з різними параметрами — окремі позиції', [x for x in s if x[0]=='sword'] == [('sword',1),('sword',1)])
# сортування за кількістю
G.UENV.onSort(); G.tick(1)
check(f'сортування «Кількість»: {slots()[:2]}', G.TEXT['sort']=='Кількість' and slots()[0]==('coalore',1800))
G.UENV.onSort(); G.UENV.onSort(); G.tick(1)
# пошук кирилицею
G.SEARCH = 'ЗАЛІЗ'; G.UENV.onSearch(); G.tick(1)
check(f'пошук «ЗАЛІЗ» (регістр не важить): {slots()}', slots() == [('ironore', 700)])
G.SEARCH = ''; G.UENV.onSearch(); G.tick(1)
# взяти стак
G.UENV.onItem('i0')   # за назвою: Вугілля < Залізна руда < Меч
G.tick(3)
check(f'ЛКМ: стак вугілля в курсор {G.SWAP.name if G.SWAP else None} x{G.SWAP.count if G.SWAP else 0}, у мережі {G.total("coalore")}', G.SWAP and G.SWAP.name=='coalore' and G.SWAP.count==1000 and G.total('coalore')==800)
# покласти назад (курсор повний) -> у скриню з вугіллям
G.UENV.onItem('i0'); G.tick(3)
check(f'ЛКМ з повним стаком у курсорі — поклав назад: курсор {G.SWAP}, у мережі {G.total("coalore")}', G.SWAP is None and G.total('coalore')==1800)
# ПКМ = 1 шт.
G.UENV.onItemRight('i0'); G.tick(3)
check(f'ПКМ: 1 шт. ({G.SWAP.name if G.SWAP else None} x{G.SWAP.count if G.SWAP else 0})', G.SWAP and G.SWAP.count==1)
G.SWAP=None
# покласти новий предмет із курсора -> сховище станції
G.SWAP = G.L_dirt if False else None
L.execute('SWAP = { name = "dirtmaterial", count = 300 }')
G.UENV.onItem('i10'); G.tick(3)
hub_dirt = sum(it.count for it in G.HUB.slots.values() if it.name=='dirtmaterial')
check(f'новий предмет із курсора -> сховище станції ({hub_dirt})', G.SWAP is None and hub_dirt==300)
# зсипати схоже: вугілля й залізо з інвентаря, землю (300 в інвентарі, вже є в мережі) теж; фарбу (нема в мережі) — ні
L.execute('INV.dirtmaterial = 50'); G.tick(6)
G.UENV.onDump(); G.tick(3)
check(f'«Зсипати схоже»: інвентар {dict(G.INV)} ; статус «{G.TEXT["status"]}»', G.INV['coalore']==0 and G.INV['ironore']==0 and G.INV['dirtmaterial']==0 and G.INV['glowpaint']==7 and 'Зсипано' in G.TEXT['status'])
check(f'вугілля пішло в скриню з вугіллям, залізо — у скриню з рудами', G.total('coalore')==1800-1+250 and sum(it.count for it in G.C2.slots.values() if it.name=='ironore')==740)
# буфер: покладене в термінал іде в мережу
L.execute('TERM.slots[0] = { name = "glowpaint", count = 7 }; INV.glowpaint = 0')
G.tick(5)
check(f'буфер термінала порожній, фарба в мережі ({G.total("glowpaint")})', G.TERM.slots[0] is None and G.total('glowpaint')==7)
# мережа заповнена: залишок повертається
L.execute('for _, e in pairs({HUB, C1, C2}) do for s = 0, e.size - 1 do if not e.slots[s] then e.slots[s] = { name = "dirtmaterial", count = 1000 } end end end')
L.execute('SWAP = { name = "copperore", count = 500 }')
G.UENV.onItem('i3'); G.tick(3)
check(f'усе повне -> мідь лишилась у курсорі: {G.SWAP.name if G.SWAP else None} x{G.SWAP.count if G.SWAP else 0}; «{G.TEXT["status"]}»', G.SWAP and G.SWAP.count==500 and 'повернуто' in G.TEXT['status'])
L.execute('TERM.slots[3] = { name = "copperore", count = 20 }')
G.tick(5)
check('буфер, коли мережа повна, тримає предмет у собі', G.TERM.slots[3] and G.TERM.slots[3].count==20)
# без станції
L.execute('ENT[10] = nil'); G.tick(6)
check(f'без станції — підказка: «{G.TEXT["status"]}»', 'нема станції' in G.TEXT['status'])

# кількість понад 1000: у слоті 1 шт., підпис — справжня кількість
fmt = G.UENV.SmartTermFmt
check(f'формат кількості: {fmt(1800)}, {fmt(25300)}, {fmt(40000)}, {fmt(1200000)}', (fmt(1800), fmt(25300), fmt(40000), fmt(1200000)) == ('1800','25.3k','40k','1.2M'))
# 6 рядів по 20 скринь через одну, станція з краю (як у гравця): мережа має бачити всі 120
L.execute('''
for id in pairs(ENT) do ENT[id] = nil end
HUB = addObj(10, "smartlogisticshub", { 0, 0 }, 16)
TERM = addObj(50, "smartterminal", { 2, 0 }, 7)
local id = 1000
for row = 0, 5 do
  for i = 0, 19 do
    local x, y = 3 + i * 3, row * 4
    addObj(id, "woodenchest", { x, y }, 16).slots[0] = { name = "coalore", count = 1000 }
    addObj(id + 1, "smartlogisticsmarker", { x, y + 1 }, nil)
    id = id + 2
  end
end
TENV = newEnv(TERM); loadInto("/objects/smartterminal/smartterminal.lua", TENV); TENV.init()
UENV.init()
''')
G.tick(8)
check(f'120 скринь у 6 рядах, станція з краю: {G.TEXT["net"]}, вугілля {slots()[:1]}', 'скринь: 121' in str(G.TEXT['net']) and slots()[0] == ('coalore', 120000))
check(f'після завантаження немає «Шукаю станцію»: «{G.TEXT["status"]}»', 'Шукаю' not in str(G.TEXT['status']))
cbs = {w[k] for w in pane['gui'].values() for k in ('callback','rightClickCallback','enterKey','escapeKey') if k in w}
check('усі колбеки є в скрипті вікна', all(G.UENV[c] is not None for c in cbs) and set(pane['scriptWidgetCallbacks']) >= cbs)
print('\nУСЕ ГАРАЗД' if ok else '\nЄ ПОМИЛКИ')
