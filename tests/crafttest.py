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
pane = json.load(open(R + '/interface/smartdrones/craftterminal.config'))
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

INDEX = {"recipes": [
  {"o": "torch", "c": 4, "i": [["coalore", 1], ["plantfibre", 1]], "g": ["plain", "craftingtable"]},
  {"o": "ironbar", "c": 1, "i": [["ironore", 2]], "g": ["furnace"]},
  {"o": "steelbar", "c": 1, "i": [["ironbar", 1], ["coalore", 1]], "g": ["furnace2"]},
  {"o": "secretthing", "c": 1, "i": [["coalore", 1]], "g": ["plain"]},
  {"o": "pixelthing", "c": 1, "i": [["coalore", 1]], "m": {"money": 50}, "g": ["plain"]},
  {"o": "freeplate", "c": 1, "i": [], "g": ["anvil"]}
]}
G.INDEX = L.table_from(INDEX, recursive=True)
L.execute(r"""
MAXSTACK.torch = 1000; MAXSTACK.ironbar = 1000; MAXSTACK.steelbar = 1000; MAXSTACK.plantfibre = 1000; MAXSTACK.pixelthing = 1; MAXSTACK.freeplate = 1000
local OBJ = {
  furnace = { shortdescription = "Піч", upgradeStages = {
      { interactData = { config = "/interface/windowconfig/furnace.config", filter = { "furnace" } } },
      { interactData = { config = "/interface/windowconfig/furnace.config", filter = { "furnace", "furnace2" } } } },
    startingUpgradeStage = 1 },
  anvilthing = { shortdescription = "Ковадло", interactData = "/interface/windowconfig/anvil.config" },
  dirtmaterial = { shortdescription = "Земля", category = "block" },
}
local oldItemConfig = root.itemConfig
root.itemConfig = function(n)
  local name = type(n) == "table" and n.name or n
  if OBJ[name] then return { config = OBJ[name] } end
  return oldItemConfig(n)
end
root.assetJson = function(p)
  if p == "/smartdrones_recipes.json" then if NO_INDEX then error("no") end return INDEX end
  if p == "/interface/windowconfig/anvil.config" then return { filter = { "anvil" }, requiresBlueprint = false } end
  if p == "/interface/windowconfig/furnace.config" then return { requiresBlueprint = true } end
  return CFG
end
HUB = addObj(10, "smartlogisticshub", { 100, 100 }, 16)
MK1 = addObj(20, "smartlogisticsmarker", { 120, 100 }, nil)
C1 = addObj(21, "woodenchest", { 121, 100 }, 16)
TERM = addObj(50, "smartcraftterminal", { 110, 100 }, 23)
HUB.slots[0] = { name = "coalore", count = 30 }
C1.slots[0] = { name = "ironore", count = 9 }; C1.slots[1] = { name = "plantfibre", count = 5 }
TENV = newEnv(TERM)
TENV.config = { getParameter = function(k) if k == "bufferSlots" then return 7 end end }
loadInto("/objects/smartterminal/smartterminal.lua", TENV)
TENV.init()
INV = {}; INVCAP = 100000; GIVEN = {}; SWAP = nil; TEXT, SLOTS, VIS = {}, {}, {}
PIXELS = 120
KNOWN = { torch = true, ironbar = true, steelbar = true, pixelthing = true }
DROPS = {}
world.itemDropQuery = function(p, r) local o = {} for id, d in pairs(DROPS) do o[#o + 1] = id end table.sort(o) return o end
world.takeItemDrop = function(id) local d = DROPS[id]; DROPS[id] = nil; return d end
local en = world.entityName
world.entityName = function(id) if DROPS[id] then return DROPS[id].name end return en(id) end
world.spawnItem = function(it, pos) DROPS[#DROPS + 1000] = it end
NEXTDROP = 5000
UENV = setmetatable({}, { __index = _G })
UENV.self = {}
UENV.config = { getParameter = function(k) if k == "craftTerminal" then return true end end }
UENV.pane = { containerEntityId = function() return 50 end, dismiss = function() end }
UENV.require = function(p) loadInto(p, UENV) end
UENV.widget = { setText = function(n, t) TEXT[n] = t end, setItemSlotItem = function(n, it) SLOTS[n] = it end,
  getText = function(n) return SEARCH or "" end, setVisible = function(n, v) VIS[n] = v end, active = function(n) return true end,
  -- як у грі: повертає лише перший предмет (так поводився itemGridItems у гравця)
  itemGridItems = function(n) for s = 7, 22 do if TERM.slots[s] then return { TERM.slots[s] } end end return {} end }
local function count() local s = 0 for _, n in pairs(INV) do s = s + n end return s end
UENV.player = { id = function() return 1 end,
  swapSlotItem = function() return SWAP end, setSwapSlotItem = function(it) SWAP = it end,
  giveItem = function(it) local room = math.max(0, INVCAP - count()); local n = math.min(room, it.count)
    INV[it.name] = (INV[it.name] or 0) + n
    if n < it.count then NEXTDROP = NEXTDROP + 1; DROPS[NEXTDROP] = { name = it.name, count = it.count - n } end end,
  hasCountOfItem = function(it) return INV[it.name] or 0 end,
  consumeItem = function(it) local n = INV[it.name] or 0 if n >= it.count then INV[it.name] = n - it.count return it end return nil end,
  blueprintKnown = function(it) return KNOWN[it.name] == true end,
  currency = function(c) return c == "money" and PIXELS or 0 end,
  consumeCurrency = function(c, n) if PIXELS >= n then PIXELS = PIXELS - n return true end return false end }
ENT[1] = { id = 1, name = "player", pos = { 110, 100 }, handlers = {} }
loadInto("/interface/smartdrones/terminal_ui.lua", UENV)
UENV.init()
function tick(n) for _ = 1, (n or 1) do UENV.update(0.2); flush(); TENV.update(0.2) end end
function total(name) local s = 0 for _, e in pairs(ENT) do if e.size and e.id ~= 50 then for _, it in pairs(e.slots) do if it.name == name then s = s + it.count end end end end return s end
""")
def shown():
    out = []
    for i in range(54):
        it = G.SLOTS['i%d' % i]
        if it: out.append((it.name, re.sub(r'\^[^;]*;', '', str(G.TEXT['c%d' % i]))))
    return out
G.tick(6)
check('склад працює як і раніше (вугілля в списку)', any(G.SLOTS['i%d'%i] and G.SLOTS['i%d'%i].name=='coalore' for i in range(54)))
check('у режимі складу видно буфер, станції сховані', G.VIS['itemGrid'] and not G.VIS['itemGrid2'])
G.UENV.onMode(); G.tick(2)
check(f'режим крафту: станції видно, буфер сховано, кнопка «{G.TEXT["modeBtn"]}»', G.VIS['stBtn'] and not G.VIS['itemGrid'] and G.TEXT['modeBtn']=='Склад')
s = shown()
check(f'без станцій — лише ручний крафт, відомі креслення, спершу доступні: {s}', s == [('pixelthing','2'), ('torch','5')])
# станції в слотах
L.execute('TERM.slots[7] = { name = "furnace", count = 1 }; TERM.slots[12] = { name = "anvilthing", count = 1 }')
G.tick(8)
check(f'станції зі старих слотів перенесено в список термінала: {[x.name for x in G.TENV.storage.stations.values()]}', [x.name for x in G.TENV.storage.stations.values()] == ['furnace','anvilthing'] and G.TERM.slots[7] is None)
s = shown()
check(f'піч I + ковадло (без креслень): {s}', dict(s) == {'torch':'5','pixelthing':'2','ironbar':'4','freeplate':'999'} and 'steelbar' not in dict(s))
L.execute('TENV.storage.stations = { { name = "furnace", count = 1, parameters = { startingUpgradeStage = 2 } }, { name = "anvilthing", count = 1 } }')
G.tick(8)
check(f'піч II (апгрейд) додає сталь: {shown()}', 'steelbar' in dict(shown()))
# 40 станцій (без обмеження): ковадло 40-м — його рецепти є
L.execute('local s = { { name = "furnace", count = 1, parameters = { startingUpgradeStage = 2 } } }; for i = 2, 39 do s[i] = { name = "furnace", count = 1 } end; s[40] = { name = "anvilthing", count = 1 }; TENV.storage.stations = s')
G.tick(8)
check(f'40 станцій, ковадло 40-ве: «{G.TEXT["stBtn"]}», його рецепт є: {"freeplate" in dict(shown())}', 'freeplate' in dict(shown()) and 'Станції: 40' in str(G.TEXT['stBtn']))
L.execute('TENV.storage.stations = { { name = "furnace", count = 1, parameters = { startingUpgradeStage = 2 } }, { name = "anvilthing", count = 1 } }'); G.tick(8)
# не-станція у прихованих слотах (Shift+клік) іде в мережу
L.execute('TERM.slots[9] = { name = "dirtmaterial", count = 5 }'); G.tick(8)
check(f'не-станція з прихованого слота пішла в мережу: земля {G.total("dirtmaterial")}, слот {G.TERM.slots[9]}', G.total('dirtmaterial') == 5 and G.TERM.slots[9] is None)
# пошук
G.SEARCH='торч'; G.UENV.onSearch(); G.tick(1)
G.SEARCH='ironbar'; G.UENV.onSearch(); G.tick(1)
check(f'пошук у крафті: {shown()}', [x[0] for x in shown()]==['ironbar'])
G.SEARCH=''; G.UENV.onSearch(); G.tick(1)
# вибір і крафт
idx = [x[0] for x in shown()].index('ironbar')
G.UENV.onItem('i%d' % idx); G.tick(1)
check(f'вибраний рецепт: «{G.TEXT["selName"]}», інгредієнт {G.SLOTS["g0"].name} {G.TEXT["gc0"]}', 'x1' in str(G.TEXT['selName']) and G.SLOTS['g0'].name=='ironore' and '9/2' in str(G.TEXT['gc0']))
G.UENV.onCraft10(); G.tick(3)
check(f'x10, а руди на 4: зроблено 4 злитки, в інвентарі {G.INV["ironbar"]}, руди лишилось {G.total("ironore")}', G.INV['ironbar']==4 and G.total('ironore')==1)
# пікселі
idx = [x[0] for x in shown()].index('pixelthing')
G.UENV.onItem('i%d' % idx); G.UENV.onCraftMax(); G.tick(3)
check(f'рецепт з пікселями: стак 1 -> 1 шт., пікселі 120->{G.PIXELS}', G.INV['pixelthing']==1 and G.PIXELS==70)
# повний інвентар: результат у мережу
L.execute('INVCAP = 6 + 0')   # уже 5 предметів (4 злитки + 1 штука) -> місце на 1
idx = [x[0] for x in shown()].index('torch')
G.UENV.onItem('i%d' % idx); G.UENV.onCraft1(); G.tick(4)
check(f'інвентар майже повний: 1 смолоскип у тебе, 3 у скринях ({G.total("torch")}); «{G.TEXT["status"]}»', G.INV['torch']==1 and G.total('torch')==3 and 'скрині' in str(G.TEXT['status']))
# крафт, коли інгредієнти зникли
L.execute('INVCAP = 100000')
idx = [x[0] for x in shown()].index('torch')
G.UENV.onItem('i%d' % idx)
L.execute('for s = 0, 15 do if C1.slots[s] and C1.slots[s].name == "plantfibre" then C1.slots[s] = nil end end')
G.UENV.onCraft1(); G.tick(3)
check(f'інгредієнти зникли між оновленнями: нічого не забрано, «{G.TEXT["status"]}»', G.total('coalore')==28 and ('Не вийшло' in str(G.TEXT['status']) or 'Не вистачає' in str(G.TEXT['status'])))
# без списку рецептів
L.execute('NO_INDEX = true'); G.UENV.init(); G.UENV.onMode(); G.tick(2)
check(f'без списку рецептів — підказка: «{G.TEXT["status"]}»', 'make_recipe_index' in str(G.TEXT['status']))

# ================= багатоступеневий крафт =================
INDEX2 = {"recipes": [
  {"o": "ironbar", "c": 1, "i": [["ironore", 2]], "g": ["furnace"]},
  {"o": "steelbar", "c": 1, "i": [["ironbar", 1], ["coalore", 1]], "g": ["furnace2"]},
  {"o": "steelplate", "c": 1, "i": [["steelbar", 2], ["coalore", 1]], "g": ["furnace2"]},
  {"o": "torch", "c": 4, "i": [["coalore", 1], ["plantfibre", 1]], "g": ["plain"]},
  {"o": "lamp", "c": 1, "i": [["torch", 1], ["ironbar", 1]], "g": ["plain"]},
  {"o": "aaa", "c": 1, "i": [["bbb", 1]], "g": ["plain"]},
  {"o": "bbb", "c": 1, "i": [["aaa", 1]], "g": ["plain"]},
  {"o": "cyc", "c": 1, "i": [["aaa", 1]], "g": ["plain"]},
  {"o": "gem", "c": 1, "i": [["unobtainium", 1]], "g": ["nostation"]},
  {"o": "gem", "c": 1, "i": [["coalore", 3]], "g": ["plain"]},
  {"o": "ring", "c": 1, "i": [["gem", 1]], "g": ["plain"]},
] + [{"o": f"l{k}", "c": 1, "i": [[f"l{k+1}" if k < 8 else "coalore", 1]], "g": ["plain"]} for k in range(1, 9)]}
G.INDEX = L.table_from(INDEX2, recursive=True)
L.execute(r"""
NO_INDEX = false
for s = 0, 15 do HUB.slots[s] = nil; C1.slots[s] = nil end
HUB.slots[0] = { name = "coalore", count = 3 }
C1.slots[0] = { name = "ironore", count = 9 }; C1.slots[1] = { name = "plantfibre", count = 5 }
TENV.storage.stations = { { name = "furnace", count = 1, parameters = { startingUpgradeStage = 2 } }, { name = "anvilthing", count = 1 } }
INV = {}; PIXELS = 0
KNOWN = setmetatable({}, { __index = function() return true end })
""")
G.UENV.init(); G.UENV.onMode(); G.tick(4)
def pick(name):
    names = [x[0] for x in shown()]
    G.UENV.onItem('i%d' % names.index(name)); G.tick(1)
pick('steelplate')
check(f'сталева пластина: план «{G.TEXT["planLbl"]}», залізний злиток — помаранчевий: {G.TEXT["gc0"]}',
      'Спершу' in str(G.TEXT['planLbl']) and 'ironbar x2' in str(G.TEXT['planLbl']) and 'steelbar x2' in str(G.TEXT['planLbl']) and '^orange;' in str(G.TEXT['gc0']))
G.UENV.onCraft1(); G.tick(2)
check(f'перше натискання — лише показ плану: «{G.TEXT["status"]}», нічого не взято (руда {G.total("ironore")})', 'Натисни ще раз' in str(G.TEXT['status']) and G.total('ironore') == 9)
G.UENV.onCraft1(); G.tick(4)
check(f'друге — крафт: пластина в інвентарі {G.INV["steelplate"] if "steelplate" in G.INV else 0}, руда 9->{G.total("ironore")}, вугілля 3->{G.total("coalore")}, злитків у скринях {G.total("ironbar")}+{G.total("steelbar")}',
      G.INV['steelplate'] == 1 and G.total('ironore') == 5 and G.total('coalore') == 0 and G.total('ironbar') == 0 and G.total('steelbar') == 0)
# спільний інгредієнт: вугілля потрібне і в пластині, і в сталі -> рахується один раз
L.execute('HUB.slots[0] = { name = "coalore", count = 2 }')
G.tick(6); pick('steelplate')
check(f'вугілля 2, а треба 3 (2 на сталь + 1 на пластину): «{G.TEXT["planLbl"]}»', 'Бракує' in str(G.TEXT['planLbl']) and 'Вугілля 1' in str(G.TEXT['planLbl']))
# надлишок: лампа = смолоскип (рецепт дає 4) + залізний злиток (з руди)
L.execute('HUB.slots[0] = { name = "coalore", count = 5 }')
G.tick(6); pick('lamp')
G.UENV.onCraft1(); G.UENV.onCraft1(); G.tick(4)
check(f'лампа: зайві 3 смолоскипи лишились у скринях ({G.total("torch")}), лампа в інвентарі', G.INV['lamp'] == 1 and G.total('torch') == 3)
# цикл
pick('cyc')
check(f'цикл A<->B не зависає: «{G.TEXT["planLbl"]}»', 'Бракує' in str(G.TEXT['planLbl']))
# кілька рецептів: перший на станції, якої нема, — береться другий
pick('ring')
check(f'каблучка: камінь з другого рецепта (вугілля), план «{G.TEXT["planLbl"]}»', 'Спершу' in str(G.TEXT['planLbl']) and 'gem x1' in str(G.TEXT['planLbl']))
# глибина: l1 <- l2 <- ... <- l8 <- вугілля (8 рівнів) — понад межу 6
pick('l1')
check(f'ланцюг глибше 6 рівнів не планується: «{G.TEXT["planLbl"]}»', 'Бракує' in str(G.TEXT['planLbl']))
pick('l3')
check(f'ланцюг у 6 рівнів планується: «{G.TEXT["planLbl"]}»', 'Спершу' in str(G.TEXT['planLbl']))
# x10 при ресурсах на менше: робить скільки можна
L.execute('for s = 0, 15 do C1.slots[s] = nil end; C1.slots[0] = { name = "ironore", count = 6 }; HUB.slots[0] = { name = "coalore", count = 50 }')
L.execute('INV = {}')
G.tick(6); pick('steelbar')
G.UENV.onCraft10(); G.UENV.onCraft10(); G.tick(4)
check(f'x10 сталі, а руди на 3: зроблено {G.INV["steelbar"] if "steelbar" in G.INV else 0}', G.INV['steelbar'] == 3 and G.total('ironore') == 0)
# зупинка посередині: між планом і виконанням руду забрали
L.execute('C1.slots[0] = { name = "ironore", count = 4 }; INV = {}')
G.tick(6); pick('steelplate')
G.UENV.onCraft1()
L.execute('C1.slots[0] = nil; for s = 1, 15 do C1.slots[s] = nil end')
G.UENV.onCraft1(); G.tick(4)
check(f'руду забрали посеред крафту: «{G.TEXT["status"]}», нічого не зникло (вугілля {G.total("coalore")})', ('Не вийшло' in str(G.TEXT['status']) or 'Зупинено' in str(G.TEXT['status'])) and G.total('coalore') == 47 and 'steelplate' not in G.INV)

# ================= категорії =================
L.execute(r"""
TYPES = { ironbar = "generic", steelbar = "generic", steelplate = "generic", torch = "object", lamp = "object",
  sword = "activeitem", helmet = "headarmor", pick = "miningtool", dirtmaterial = "material", soup = "consumable", ironore = "generic", coalore = "generic" }
root.itemType = function(n) return TYPES[n] or "generic" end
CATS.ironbar = "craftingMaterial"; CATS.steelbar = "craftingMaterial"; CATS.torch = "light"; CATS.lamp = "light"
CATS.sword = "broadsword"; CATS.helmet = "headarmour"; CATS.pick = "Tool"; CATS.soup = "preparedFood"; CATS.ironore = "ore"
""")
B = {n: G.UENV.SmartTermBucket(n, L.table_from({'category': c})) for n, c in
     [('sword','broadsword'),('helmet','headarmour'),('pick','Tool'),('ironbar','craftingMaterial'),('dirtmaterial','block'),
      ('torch','light'),('soup','preparedFood'),('ironore','ore')]}
check(f'категорії предметів: {B}', B == {'sword':'weapon','helmet':'armor','pick':'tool','ironbar':'res','dirtmaterial':'build','torch':'furn','soup':'food','ironore':'res'})
# FU-шні нестандартні категорії
B2 = {c: G.UENV.SmartTermBucket('x', L.table_from({'category': c})) for c in ['swtjc_ewg_battleRifle','Rapier','eppAugment','enviroProtectionPack','^orange;Centrifuge^reset;','seed','decorative','storage']}
L.execute('TYPES.x = "activeitem"')
B2['swtjc_ewg_battleRifle'] = G.UENV.SmartTermBucket('x', L.table_from({'category': 'swtjc_ewg_battleRifle'}))
B2['Rapier'] = G.UENV.SmartTermBucket('x', L.table_from({'category': 'Rapier'}))
check(f'нестандартні категорії FU: {B2}', B2['swtjc_ewg_battleRifle']=='weapon' and B2['Rapier']=='weapon' and B2['eppAugment']=='armor' and B2['enviroProtectionPack']=='armor' and B2['seed']=='food' and B2['decorative']=='furn' and B2['storage']=='furn')
# вкладки у вікні: крафт (сітка 45); скрипт заново, щоб кеш назв/категорій зібрався з новими типами
L.execute('loadInto("/interface/smartdrones/terminal_ui.lua", UENV)')
G.UENV.init(); G.UENV.onMode(); G.tick(4)
check('сітка крафт-термінала — 45 слотів (5 рядів під вкладками)', 'i44' in pane['gui'] and 'i45' not in pane['gui'])
allr = [x[0] for x in shown()]
G.UENV.onTab('tab_res'); G.tick(1)
res = [x[0] for x in shown()]
check(f'вкладка «Ресур»: {res} (з {len(allr)})', {'ironbar','steelbar'} <= set(res) and 'lamp' not in res and 'torch' not in res and '^#ffd24a;' in str(G.TEXT['tab_res']))
G.UENV.onTab('tab_furn'); G.tick(1)
check(f'вкладка «Меблі»: {[x[0] for x in shown()]}', set(x[0] for x in shown()) <= {'torch','lamp'} and len(shown()) >= 1)
G.UENV.onTab('tab_all'); G.tick(1)
check('вкладка «Усі» повертає все', [x[0] for x in shown()] == allr)
# склад теж фільтрується
G.UENV.onMode(); G.UENV.onTab('tab_res'); G.tick(2)
st = [x[0] for x in shown()]
check(f'склад, вкладка «Ресур»: {st}', 'coalore' in st and 'torch' not in st and 'lamp' not in st)
G.UENV.onTab('tab_all')
cbs = {w[k] for w in pane['gui'].values() for k in ('callback','rightClickCallback','enterKey','escapeKey') if k in w}
check('усі колбеки крафт-вікна є в скриптах', all(G.UENV[c] is not None for c in cbs) and set(pane['scriptWidgetCallbacks']) >= cbs)
print('\nУСЕ ГАРАЗД' if ok else '\nЄ ПОМИЛКИ')
