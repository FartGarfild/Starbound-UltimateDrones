import os
MOD_ROOT = os.environ.get('MOD_ROOT') or os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'UltimateDrones'))
os.chdir(os.path.dirname(os.path.abspath(__file__)))
import json, re
from lupa import lua53
R=MOD_ROOT
C=json.loads(re.sub(r'//[^\n]*','',open(R+'/smartdrones.config').read()))
pane=json.load(open(R+'/interface/scripted/smartdrones/modules.config'))
L=lua53.LuaRuntime(unpack_returned_tuples=True)
L.globals().ASSET=L.table_from(C, recursive=True)
L.execute('''
self = {}
ARR = {}
function tojson(v)
  if type(v) ~= "table" then return v end
  if next(v) == nil then return setmetatable({}, ARR) end
  local r = {}; for k, x in pairs(v) do r[k] = tojson(x) end; return r
end
function badDescriptor(it) return type(it) == "table" and getmetatable(it.parameters) == ARR end

TEXT, SLOTS = {}, {}
AUG = {
  extraspringaugment = { type = "back", name = "extraspring", effects = { "nofalldamage", "jumpboostaugment" } },
  extragravityaugment = { type = "back", name = "extragravity", effects = { "gravitynormalizationaugment" } },
  extraresistanceaugment = { type = "back", name = "extraresistance", effects = { "resistanceaugment" } },
}
BACK = { name = "smartdronepack3", count = 1, parameters = {} }
SWAP = nil
root = { assetJson = function(p) if p and p:find("augmentMap") then return { extraspring = "extraspringaugment" } end return ASSET end,
  itemConfig = function(it) if badDescriptor(it) then error("bad descriptor") end
    local n = type(it) == "table" and it.name or it; return { config = { augment = AUG[n] } } end }
widget = { setText = function(n, t) TEXT[n] = t end,
  setItemSlotItem = function(n, it) if badDescriptor(it) then error("parameters must be an object") end SLOTS[n] = it end, itemSlotItem = function(n) return SLOTS[n] end }
-- як у грі: Lua -> JSON, порожня таблиця стає масивом "[]"
-- як показав лог гри: параметри рюкзака через setEquippedItem НЕ зберігаються
PROPS, PROP_BROKEN, GIVEN = {}, false, {}
player = { equippedItem = function(s) return tojson(BACK) end,
  setEquippedItem = function(s, it) if EQUIP_WORKS then BACK = tojson(it) end end,
  getProperty = function(k) return tojson(PROPS[k]) end,
  setProperty = function(k, v) if not PROP_BROKEN then PROPS[k] = tojson(v) end end,
  giveItem = function(it) GIVEN[#GIVEN + 1] = it end,
  swapSlotItem = function() return SWAP end, setSwapSlotItem = function(it) SWAP = it end }
pane = { dismiss = function() end }
function require(p) local f = assert(io.open(MOD_ROOT .. p)); local s = f:read("a"); f:close(); assert(load(s, "@" .. p))() end
''')
L.globals().MOD_ROOT=R
L.execute(open(R+'/interface/scripted/smartdrones/modules_gui.lua').read())
G=L.globals()
def item(name,count=1): return L.table_from({'name':name,'count':count,'parameters':{}}, recursive=True)
def mods(fam=None):
    fam = fam or (re.sub(r'\d+$','',G.BACK.name) if G.BACK else None)
    allm = G.PROPS['smartdrones_modules']
    m = allm[fam] if (allm and fam) else None
    return {k[1:]:(v.name, v.count) for k,v in m.items()} if m else {}
def swap(): return (G.SWAP.name, G.SWAP.count) if G.SWAP else None
ok=True
def check(n,c):
    global ok; ok&=bool(c); print(('OK  ' if c else 'FAIL'), n)
cbs={w['callback'] for w in pane['gui'].values() if 'callback' in w}
check(f'колбеки вікна є в скрипті: {sorted(cbs)}', all(G[c] is not None for c in cbs) and set(pane['scriptWidgetCallbacks'])>=cbs)
G.init()
check(f'рюкзак III: {G.TEXT["status"]} | підписи {[G.TEXT["lbl%d"%i] for i in (1,2,3)]}', G.self.allowed==2 and G.TEXT['lbl3'].endswith('недоступно'))
G.SWAP=item('extraspringaugment'); G.onSlot('slot1')
check(f'пружина в слот 1 -> рюкзак {mods()}, курсор {swap()}', mods()=={'1':('extraspringaugment',1)} and swap() is None)
G.SWAP=item('ironore',5); G.onSlot('slot2')
check(f'руда не приймається: {G.TEXT["status"]} | курсор {swap()}', mods()=={'1':('extraspringaugment',1)} and swap()==('ironore',5))
G.SWAP=item('extragravityaugment'); G.onSlot('slot3')
check(f'слот 3 недоступний на III рівні: {G.TEXT["status"]}', '3' not in mods() and swap()==('extragravityaugment',1))
G.SWAP=item('extraresistanceaugment',3); G.onSlot('slot2')
check(f'зі стака 3 береться 1 -> рюкзак {mods()}, курсор {swap()}', mods().get('2')==('extraresistanceaugment',1) and swap()==('extraresistanceaugment',2))
G.onSlot('slot2')
check(f'у зайнятий слот зі стаком не кладе: {G.TEXT["status"]} | курсор {swap()}', mods().get('2')==('extraresistanceaugment',1) and swap()==('extraresistanceaugment',2))
G.SWAP=None; G.onSlot('slot1')
check(f'порожнім курсором забрав модуль 1 -> курсор {swap()}, рюкзак {mods()}', swap()==('extraspringaugment',1) and '1' not in mods())
G.SWAP=item('extragravityaugment'); 
G.onSlot('slot2')
check(f'обмін: гравітація в слот 2, у курсорі ... -> {swap()}, рюкзак {mods()}', False if swap() is None else True)
before=mods()
G.BACK=L.table_from({'name':'smartdronepack4','count':1,'parameters':{}}, recursive=True); G.update(0.1)
check(f'рюкзак IV тієї ж родини -> слотів {G.self.allowed}, модулі з III на місці {mods()}', G.self.allowed==3 and mods()==before and G.SLOTS['slot2'] and G.SLOTS['slot2'].name==before['2'][0])
G.BACK=L.table_from({'name':'smartdronepack','count':1,'parameters':{}}, recursive=True); G.update(0.1)
check(f'рюкзак I -> додаткових слотів {G.self.allowed}', G.self.allowed==0)
G.SWAP=None; G.onSlot('slot2')
check(f'модуль у недоступному слоті можна забрати (рюкзак I): курсор {swap()}', swap()==('extragravityaugment',1) and '2' not in mods())
G.BACK=None; G.update(0.1); G.SWAP=item('extraspringaugment'); G.onSlot('slot1')
check(f'без рюкзака дронів нічого не робить: {G.TEXT["status"]} | курсор {swap()}', swap()==('extraspringaugment',1))

# --- комбінований рюкзак: модулі зберігаються в персонажі, окремо від шахтарського ---
G.SWAP=None
G.BACK=L.table_from({'name':'smartcombopack3','count':1,'parameters':{}}, recursive=True); G.update(0.1)
G.SWAP=item('extraspringaugment'); G.onSlot('slot1')
G.SWAP=item('extraresistanceaugment'); G.onSlot('slot2')
check(f'комбо III: обидва модулі збережено {mods()}, у слотах {[G.SLOTS["slot%d"%i].name if G.SLOTS["slot%d"%i] else None for i in (1,2)]}',
      mods()=={'1':('extraspringaugment',1),'2':('extraresistanceaugment',1)} and G.SLOTS['slot1'] and G.SLOTS['slot2'] and swap() is None)
check(f'шахтарський рюкзак має свої модулі окремо: {mods("smartdronepack")}', mods('smartdronepack') != mods())
# ефекти для рюкзака рахує скрипт гравця з того ж сховища
res = L.eval('''(function()
  local env = setmetatable({}, { __index = _G })
  env.H = {}
  env.message = { setHandler = function(n, f) env.H[n] = f end }
  local f = assert(io.open(MOD_ROOT .. "/scripts/smartdrone/playergive.lua")); local src = f:read("a"); f:close()
  assert(load(src, "@playergive.lua", "t", env))()
  env.init()
  return env.H.smartDrone_getSettings()
end)()''')
effs = sorted(res.modules.values())
check(f'ефекти модулів комбо-рюкзака дійдуть до рюкзака: {effs}', set(effs)=={'jumpboostaugment','nofalldamage','resistanceaugment'})
# старі дані в параметрах рюкзака (попередня версія) переносяться в персонажа
G.BACK=L.eval('function(t) local b = { name = "smartcombatpack2", count = 1, parameters = { smartModules = { ["1"] = { name = "extraspringaugment", count = 1, parameters = setmetatable({}, ARR) } } } }; return b end')(None)
G.update(0.1)
check(f'старий модуль з рюкзака видно й перенесено: слот {G.SLOTS["slot1"].name if G.SLOTS["slot1"] else None}, персонаж {mods()}', G.SLOTS['slot1'] and G.SLOTS['slot1'].name=='extraspringaugment' and mods()=={'1':('extraspringaugment',1)})
G.SWAP=None; G.onSlot('slot1')
check(f'перенесений модуль можна забрати, і він не повертається: курсор {swap()}, персонаж {mods()}', swap()==('extraspringaugment',1) and mods()=={} and G.SLOTS['slot1'] is None)
# якщо гра не зберегла навіть персонажа — усе повертається як було
G.SWAP=None
G.BACK=L.table_from({'name':'smartcombopack4','count':1,'parameters':{}}, recursive=True); G.update(0.1)
G.PROP_BROKEN=True
G.SWAP=item('extragravityaugment'); G.onSlot('slot3')
check(f'не зберіглося -> модуль лишився на курсорі {swap()}: {G.TEXT["status"]}', swap()==('extragravityaugment',1) and 'не зберігся' in G.TEXT['status'] and '3' not in mods())
G.PROP_BROKEN=False

# --- модуль 1: рідний слот аугменту на рюкзаку ---
G.SWAP=None
G.BACK=L.table_from({'name':'smartcombopack2','count':1,'parameters':{'currentAugment':{'type':'back','name':'extraspring','displayName':'Пружина','effects':['nofalldamage']}}}, recursive=True)
G.update(0.1)
check(f'модуль 1 видно у вікні: слот {G.SLOTS["slot0"].name if G.SLOTS["slot0"] else None}, статус «{G.TEXT["status"]}»',
      G.SLOTS['slot0'] and G.SLOTS['slot0'].name=='extraspringaugment' and 'Пружина' in G.TEXT['status'] and len(G.TEXT['status'])<60)
G.EQUIP_WORKS=False
G.onNative('slot0')
for _ in range(10): G.update(0.1)
check(f'гра не дала змінити рюкзак -> модуль не задвоєно, підказка: «{G.TEXT["status"]}»', len(list(G.GIVEN.values()))==0 and 'витягувач' in G.TEXT['status'])
G.EQUIP_WORKS=True
G.onNative('slot0')
for _ in range(10): G.update(0.1)
given=[g.name for g in G.GIVEN.values()]
check(f'модуль 1 знято -> в інвентарі {given}, на рюкзаку {G.BACK.parameters["currentAugment"] if G.BACK.parameters else None}, слот {G.SLOTS["slot0"]}',
      given==['extraspringaugment'] and (G.BACK.parameters is None or G.BACK.parameters['currentAugment'] is None) and G.SLOTS['slot0'] is None)
# невідомий аугмент (не з таблиці FU) показується власною назвою й іконкою
G.BACK=L.table_from({'name':'smartdronepack2','count':1,'parameters':{'currentAugment':{'type':'back','name':'weirdaug','displayName':'Дивний','displayIcon':'/x.png'}}}, recursive=True)
G.update(0.1)
s0=G.SLOTS['slot0']
check(f'невідомий аугмент: {s0.name if s0 else None} / {s0.parameters.shortdescription if s0 and s0.parameters else None}', s0 and s0.parameters and s0.parameters.shortdescription=='Дивний')
G.EQUIP_WORKS=False

# поставити модуль 1 з курсора (у т.ч. правою кнопкою — той самий колбек)
check('ПКМ по модулю 1 — той самий колбек, що й ЛКМ', pane['gui']['slot0']['rightClickCallback']=='onNative')
G.GIVEN=L.table_from([]); G.EQUIP_WORKS=False
G.BACK=L.table_from({'name':'smartcombopack2','count':1,'parameters':{}}, recursive=True); G.update(0.1)
G.SWAP=item('extraspringaugment'); G.onNative('slot0')
for _ in range(10): G.update(0.1)
given=[g.name for g in G.GIVEN.values()]
check(f'не збереглося -> модуль повернуто {given}, на рюкзаку нічого: «{G.TEXT["status"]}»', given==['extraspringaugment'] and swap() is None and not (G.BACK.parameters and G.BACK.parameters['currentAugment']))
G.GIVEN=L.table_from([]); G.EQUIP_WORKS=True
G.SWAP=item('extraspringaugment'); G.onNative('slot0')
for _ in range(10): G.update(0.1)
check(f'поставлено модуль 1: {G.BACK.parameters["currentAugment"].name}, слот {G.SLOTS["slot0"].name}', G.BACK.parameters['currentAugment'].name=='extraspring' and G.SLOTS['slot0'].name=='extraspringaugment' and swap() is None and len(list(G.GIVEN.values()))==0)
G.SWAP=item('extraresistanceaugment'); G.onNative('slot0')
for _ in range(10): G.update(0.1)
given=[g.name for g in G.GIVEN.values()]
check(f'заміна: новий {G.BACK.parameters["currentAugment"].name}, старий повернуто {given}', given==['extraspringaugment'] and G.BACK.parameters['currentAugment'].name=='extraresistance')
G.EQUIP_WORKS=False
print('\nУСЕ ГАРАЗД' if ok else '\nЄ ПОМИЛКИ')
