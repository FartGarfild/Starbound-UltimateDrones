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
root = { assetJson = function() return ASSET end,
  itemConfig = function(it) if badDescriptor(it) then error("bad descriptor") end
    local n = type(it) == "table" and it.name or it; return { config = { augment = AUG[n] } } end }
widget = { setText = function(n, t) TEXT[n] = t end,
  setItemSlotItem = function(n, it) if badDescriptor(it) then error("parameters must be an object") end SLOTS[n] = it end, itemSlotItem = function(n) return SLOTS[n] end }
-- як у грі: Lua -> JSON, порожня таблиця стає масивом "[]"
EQUIP_BROKEN, GIVEN = false, {}
player = { equippedItem = function(s) return tojson(BACK) end,
  setEquippedItem = function(s, it) if not EQUIP_BROKEN then BACK = tojson(it) end end,
  giveItem = function(it) GIVEN[#GIVEN + 1] = it end,
  swapSlotItem = function() return SWAP end, setSwapSlotItem = function(it) SWAP = it end }
pane = { dismiss = function() end }
''')
L.execute(open(R+'/interface/scripted/smartdrones/modules_gui.lua').read())
G=L.globals()
def item(name,count=1): return L.table_from({'name':name,'count':count,'parameters':{}}, recursive=True)
def mods():
    m = G.BACK and G.BACK.parameters and G.BACK.parameters.smartModules
    return {k:(v.name, v.count) for k,v in m.items()} if m else {}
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
G.BACK=L.table_from({'name':'smartdronepack4','count':1,'parameters':{'smartModules':{'3':{'name':'extragravityaugment','count':1}}}}, recursive=True); G.update(0.1)
check(f'інший рюкзак (IV) -> слотів {G.self.allowed}, слот 3 показує його модуль: {G.SLOTS["slot3"].name if G.SLOTS["slot3"] else None}', G.self.allowed==3 and G.SLOTS['slot3'] and G.SLOTS['slot3'].name=='extragravityaugment')
G.BACK=L.table_from({'name':'smartdronepack','count':1,'parameters':{}}, recursive=True); G.update(0.1)
check(f'рюкзак I -> додаткових слотів {G.self.allowed}', G.self.allowed==0)
G.BACK=L.table_from({'name':'smartdronepack','count':1,'parameters':{'smartModules':{'2':{'name':'extragravityaugment','count':1}}}}, recursive=True); G.update(0.05); G.self.lastBack=None; G.update(0.1)
G.SWAP=None; G.onSlot('slot2')
check(f'модуль у недоступному слоті можна забрати (після зниження рівня): курсор {swap()}', swap()==('extragravityaugment',1))
G.BACK=None; G.update(0.1); G.SWAP=item('extraspringaugment'); G.onSlot('slot1')
check(f'без рюкзака дронів нічого не робить: {G.TEXT["status"]} | курсор {swap()}', swap()==('extraspringaugment',1))

# --- комбінований рюкзак: модулі з порожніми parameters (як у грі) не губляться ---
G.BACK=L.table_from({'name':'smartcombopack3','count':1,'parameters':{}}, recursive=True); G.update(0.1)
G.SWAP=item('extraspringaugment'); G.onSlot('slot1')
G.SWAP=item('extraresistanceaugment'); G.onSlot('slot2')
check(f'комбо III: обидва модулі в рюкзаку {mods()}, у слотах {[G.SLOTS["slot%d"%i].name if G.SLOTS["slot%d"%i] else None for i in (1,2)]}',
      mods()=={'1':('extraspringaugment',1),'2':('extraresistanceaugment',1)} and G.SLOTS['slot1'] and G.SLOTS['slot2'] and swap() is None)
# старі дані з parameters = [] (як зберігала попередня версія) — показуються й читаються
G.BACK=L.eval('function(t) local b = { name = "smartcombopack2", count = 1, parameters = { smartModules = { ["1"] = { name = "extraspringaugment", count = 1, parameters = setmetatable({}, ARR) } } } }; return b end')(None)
G.update(0.1)
check(f'старий збережений модуль знову видно у слоті: {G.SLOTS["slot1"].name if G.SLOTS["slot1"] else None}', G.SLOTS['slot1'] and G.SLOTS['slot1'].name=='extraspringaugment')
# гра не зберегла рюкзак — модуль повертається в інвентар
G.BACK=L.table_from({'name':'smartcombopack3','count':1,'parameters':{}}, recursive=True); G.update(0.1)
G.EQUIP_BROKEN=True
G.SWAP=item('extragravityaugment'); G.onSlot('slot1')
for _ in range(10): G.update(0.1)
given=[g.name for g in G.GIVEN.values()]
check(f'не зберіглося -> повернуто в інвентар {given}: {G.TEXT["status"]}', given==['extragravityaugment'] and 'повернув' in G.TEXT['status'])
G.EQUIP_BROKEN=False
print('\nУСЕ ГАРАЗД' if ok else '\nЄ ПОМИЛКИ')
