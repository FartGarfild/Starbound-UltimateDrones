#!/usr/bin/env python3
"""Ultimate Drones — усі імітації одним запуском.
Потрібно: Python 3 і lupa (pip install lupa). Запуск: python3 tests/run_tests.py
Кожен сценарій ганяє справжні Lua-скрипти мода на імітованому API Starbound."""
import os, json, sys, subprocess, contextlib, io
HERE = os.path.dirname(os.path.abspath(__file__))
os.chdir(HERE)
with open('sim_transport.lua', 'w') as f:
    f.write(open('sim_transport_head.lua').read() + open('sim_transport_scene.lua').read())

def load(fn):
    ns = {'__file__': os.path.join(HERE, fn)}
    with contextlib.redirect_stdout(io.StringIO()):
        exec(open(fn).read().split('\nif __name__')[0], ns)
    return ns

results = []
def case(name, fn):
    try:
        with contextlib.redirect_stdout(io.StringIO()):
            ok, info = fn()
    except Exception as e:
        ok, info = False, f'{type(e).__name__}: {e}'
    results.append(ok)
    print(('OK   ' if ok else 'FAIL ') + name + ('' if ok else f'  -> {info}'), flush=True)

A = load('runall.py'); sim = A['sim']
L = load('runlog.py'); runlog = L['runlog']
T = load('runtr.py'); runtr = T['runtr']

def mining_ok(r, inv_key):
    return (r['minedInRadius'] == r['oresInRadius'] and r['dupes'] == 0 and r['minedOutside'] == 0
            and r['protectedMined'] == 0 and r['aliveAfterHomeGone'] == 0), r

case('Шахтарський рюкзак II: уся руда в радіусі, без дублів', lambda: mining_ok(sim('sim2.lua', 'owner', 'smartdronepack2', 200), 'oreInInventory'))
case('Шахтарський рюкзак IV', lambda: mining_ok(sim('sim2.lua', 'owner', 'smartdronepack4', 300), 'oreInInventory'))
def dock1():
    r = sim('sim_load.lua', 'dock', 'smartdronedock', 600, W=1024)
    return (r['minedInRadius'] == r['oresInRadius'] and r['unloads'] == 0 and r['oreInStorage'] == 2 * r['oresInRadius'] and r['aliveEnd'] == 0), r
case('Шахтарська станція I (радіус 300, модель завантаження світу; руда скінчилась - дрони в доці)', dock1)
def dock4():
    r = sim('sim_load.lua', 'dock', 'smartdronedock4', 1200, W=3072)
    return (r['minedInRadius'] == r['oresInRadius'] and r['unloads'] == 0), r
case('Шахтарська станція IV (радіус 1200)', dock4)
def combo():
    r = sim('sim_combo.lua', 'combo', 'smartcombopack4', 300)
    return (r['enemiesAlive'] == 0 and r['critterHits'] == 0 and r['minedInRadius'] == r['oresInRadius'] and r['dupes'] == 0), r
case('Комбо-рюкзак IV: вороги знищені, руда зібрана', combo)
def combat(mode, key, secs):
    r = sim('sim_combat.lua', mode, key, secs)
    return (r['inAlive'] == 0 and (mode != 'dock' or r['drones'] == 0) and r['critterHits'] == 0 and r['badShots'] == 0 and r['dropsLeftOnGround'] == 0
            and r['aliveAfterHomeGone'] == 0), r
case('Бойова станція II: без пострілів зі стін, увесь дроп зібрано, після бою дрони в доці', lambda: combat('dock', 'smartcombatdock2', 150))
case('Бойовий рюкзак IV', lambda: combat('owner', 'smartcombatpack4', 200))
def hidden():
    r = sim('sim2.lua', 'owner', 'smartdronepack2', 60, extra='PLAYER_PROPS = { smartdrones_settings = { pack = { hidden = true } } }')
    return r['spawned'] == 0, r
case('Пульт: сховані дрони рюкзака', hidden)
def remote_override():
    r = sim('sim2.lua', 'owner', 'smartdronepack2', 120,
            extra='PLAYER_PROPS = { smartdrones_settings = { pack = { perLevel = 3, workRadius = 20, flySpeed = 35, drillTime = 0.5 } } }')
    return (r['spawned'] == 6 and set(r['droneCfg'].split()) == {'20/35/0.5'}), r
case('Пульт: perLevel × рівень, радіус/швидкість/буріння', remote_override)
AUGS = ('AUGS = { extraspringaugment = { type = "back", effects = { "nofalldamage", "jumpboostaugment" } }, '
        'extraresistanceaugment = { type = "back", effects = { "resistanceaugment", "nofalldamage" } } }; ')
def modules():
    r = sim('sim2.lua', 'owner', 'smartdronepack3', 20, extra=AUGS +
            'EQUIPPED_BACK = { name = "smartdronepack3", parameters = { smartModules = { ["1"] = { name = "extraspringaugment" }, ["2"] = { name = "extraresistanceaugment" } } } }; ')
    return (r['modulesEnd'] == 'jumpboostaugment,nofalldamage,resistanceaugment' and r['modulesAfterUnequip'] == '-' and r['uninitRecursion'] == 0), r
case('Модулі рюкзака: ефекти без дублів, знімаються з рюкзаком без рекурсії uninit (старі дані з рюкзака)', modules)
def modules_prop():
    r = sim('sim2.lua', 'owner', 'smartdronepack3', 20, extra=AUGS +
            'EQUIPPED_BACK = { name = "smartdronepack3", parameters = {} }; '
            'PLAYER_PROPS = { smartdrones_modules = { smartdronepack = { s1 = { name = "extraspringaugment", count = 1 }, s2 = { name = "extraresistanceaugment", count = 1 } } } }; ')
    return (r['modulesEnd'] == 'jumpboostaugment,nofalldamage,resistanceaugment' and r['modulesAfterUnequip'] == '-' and r['uninitRecursion'] == 0), r
case('Модулі рюкзака: ефекти з модулів, збережених у персонажі', modules_prop)
TOTAL = 'copperore=21 fish=6 gem=27 ironore=40 leather=2 money=2050 monsterdrop=5 seed=7 weirdthing=4'
def sort_normal():
    r, errs = runlog('normal', 90)
    return (r['total'] == TOTAL and r['A'] == 'copperore=20 ironore=40' and r['C'] == 'copperore=1' and r['dock'] == 'gem=7 money=50'
            and r['E1'] == 'fish=5' and r['E2'] == 'seed=7' and r['LOCKER'] == 'weirdthing=4' and not errs), r
case('Сортування станції: правила, шафки, кілька скринь на маркер', sort_normal)
def sort_fill():
    r, errs = runlog('fill', 90)
    return (r['total'] == TOTAL and r['dock'] == '' and r['F1'] == 'gem=7' and r['F2'] == 'money=50'), r
case('Сортування станції: «заповнювати порожні»', sort_fill)
def transport():
    r, errs = runtr('hub4', 300)
    return (r['far'] == '' and r['farLocker'] == '' and r['S1'] == '' and r['S2'] == '' and r['lost'] == 0
            and r['unloadedDrones'] == 0 and r['LOOP'] == 'copperore=157' and r['cargoLate'] == 0), r
case('Логістична станція: далека шахта -> склад, без втрат', transport)
def transport_fill():
    r, errs = runtr('fill', 300)
    return (sorted([r['E1'], r['E2'], r['E3']]) == ['fish=9', 'gem=1', 'weirdthing=5'] and r['lost'] == 0), r
case('Логістична станція: порожні скрині по одному типу', transport_fill)
def gone():
    r, errs = runtr('removeSource', 150)
    return '701,100' not in r['sourceRegistry'], r
case('Логістична станція: зниклий маркер «Звідки» прибирається', gone)
B = load('runbuild.py'); runbuild = B['runbuild']
def conserved(r, start):
    # блоки: інвентар + поставлене + у дронах + на землі = скільки було
    inv = dict(x.split('=') for x in r['inventoryAfterUnequip'].split()) if r['inventoryAfterUnequip'] else {}
    return sum(int(v) for v in inv.values()) + r['PLACED'] + r['groundAfterUnequip'] == start
def b_room():
    r, errs = runbuild('room', 60)
    return (r['done'] and r['bg'] == 96 and r['fgInside'] == 0 and r['door'] == 0 and r['glassKept'] and r['fgBorder'] == 30
            and r['dronesAfterUnequip'] == 0 and conserved(r, 400) and not errs), r
case('Будівельний рюкзак: кімната з проходом, чужий блок не чіпає, блоки не губляться', b_room)
def b_layers():
    r, errs = runbuild('layers', 80)
    return (r['fgAfter1'] == 34 and r['bgAfter1'] == 0 and r['done1'] and r['bgAfter2'] == 96 and r['fgAfter2'] == 34 and r['done2']), r
case('Будівництво: режим шарів — спершу стіни, потім фон', b_layers)
def b_walk():
    r, errs = runbuild('walkaway', 80)
    return (r['failedWhileStanding'] == 2 and r['fg'] == 36 and r['done'] and r['failed'] == 0), r
case('Будівництво: тайли під гравцем добудовуються, коли він відійшов', b_walk)
def b_short():
    r, errs = runbuild('shortage', 60)
    return (r['placed1'] == 10 and r['missing1'] == 'cobblestonematerial' and not r['done1'] and r['placed2'] == 28 and r['done2'] and r['inventoryAfterUnequip'] == 'cobblestonematerial=32'), r
case('Будівництво: нестача блоків — чекають, докинув — добудовують', b_short)
def b_float():
    r, errs = runbuild('floating', 90)
    return (r['pillar'] == 13 and r['frame'] == r['frameWant'] and r['airPlaced'] == 0 and conserved(r, 300)), r
case('Будівництво: опора — від землі вгору, у повітрі без опори не ставить', b_float)
def b_misc():
    r1, _ = runbuild('notblock', 10); r2, _ = runbuild('far', 60); r3, _ = runbuild('stop', 30)
    return (r1['notblock'] == 96 and r1['inv'] == 50 and r2['far1'] == 10 and r2['placed1'] == 0 and r2['placed2'] == 10
            and r3['placedAfter'] - r3['placedAtStop'] <= 8 and not r3['statusActive'] and r3['inventoryAfterUnequip'] == f"cobblestonematerial={500 - r3['PLACED']}"), (r1, r2, r3)
case('Будівництво: не-блок, задалеко, «Стоп»', b_misc)
def b_tiers():
    out = {}
    for tier in ('smartbuilderpack', 'smartbuilderpack3', 'smartbuilderpack4'):
        r, errs = runbuild('room', 60, tier); out[tier] = (r['done'], r['drones'], errs)
    return all(v[0] and not v[2] for v in out.values()) and [v[1] for v in out.values()] == [2, 6, 8], out
case('Будівельні рюкзаки I, III, IV', b_tiers)
def b_big():
    r, errs = runbuild('big', 240, 'smartbuilderpack')
    # 2 дрони x 2 види блоків: по одному походу на вид, без зайвих польотів
    return (r['done'] and r['placed'] == 496 and r['TAKES'] <= 4 and r['inventoryAfterUnequip'] == 'cobblestonematerial=1904 fubrick=1600'), r
case('Будівництво: великі стаки — мінімум польотів до рюкзака', b_big)
I = load('idletest.py')
def idle_combo():
    r = I['combo_idle']()
    return r.get('idle') == 'asleep2=0 asleep=0 awake=4 hurt=4 woke=4' and r['dupes'] == 0 and r['minedInRadius'] == r['oresInRadius'], r
case('Сон рюкзака: комбо-дрони ховаються через 1 хв без руху, прокидаються від руху й шкоди', idle_combo)
def idle_tequila():
    r, errs = runbuild('tequila', 0)
    return (r['builtFirst'] == 6 and r.get('minGap', 0) >= 2.5 and r.get('minPlayer', 0) >= 2.5 and r['n'] == 4 and r['seated'] == 4 and r['onGround'] == 4 and r['still'] == 4 and r['facing'] == 4
            and r['flyingAfterMove'] == 4 and r['nearAfterMove'] == 4 and r['seatedAgain'] == 4 and r['builtSecond'] == 9
            and r['dronesAfterUnequip'] == 0 and conserved(r, 100) and not errs), r
case('Таргани: поки є робота — будують; без руху сідають на землю біля гравця й п’ють текілу; пішов — летять за ним', idle_tequila)
RS = load('rescuetest.py')
def rescue():
    a = RS['dock_broken'](); b = RS['dock_noplayer']()
    return (a['cargoAtBreak'] > 0 and a['killedCargo'] > 0 and a['dropsAtPlayer'] == a['cargoAtBreak'] and a['dropsElsewhere'] == 0
            and b['dropsAtPlayer'] == 0 and b['dropsElsewhere'] == b['cargoAtBreak'] and a['aliveAfterHomeGone'] == 0), (a, b)
case('Речі дронів: збитий дрон і розібрана станція — вантаж під ноги гравцю; без гравця — на місці', rescue)
def ore_filter():
    a = sim('sim2.lua', 'dock', 'smartdronedock', 300, W=1024, extra='MINING_FILTER = { { at = 0, list = { "ironore" } } }')
    b = sim('sim2.lua', 'dock', 'smartdronedock', 450, W=1024, extra='MINING_FILTER = { { at = 0, list = { "ironore" } }, { at = 150, list = { "", "copperore" } } }')
    c = sim('sim2.lua', 'dock', 'smartdronedock', 600, W=1024, extra='MINING_FILTER = { { at = 0, list = { "ironore" } }, { at = 200, list = {} } }')
    return (a['minedByType'] == 'copper=0/30 fu_exoticore=0/36 fu_strangeore=0/32 iron=32/32' and a['dupes'] == 0 and a['storedFilter'] == 'ironore'
            and b['minedByType'] == 'copper=30/30 fu_exoticore=0/36 fu_strangeore=0/32 iron=32/32' and b['storedFilter'] == 'copperore'
            and c['minedInRadius'] == c['oresInRadius'] and a.get('itemParamFilter') == 'ironore'), (a['minedByType'], b['minedByType'], c['minedByType'])
case('Шахтарська станція: фільтр руди (лише вибране, зміна фільтра, очищення)', ore_filter)
def ore_filter_replace():
    # станцію розібрали й поставили знову: фільтр приходить з параметрів предмета
    r = sim('sim2.lua', 'dock', 'smartdronedock', 300, W=1024, extra='PRESET = { miningFilter = { "copperore", "", "", "" } }')
    return r['minedByType'] == 'copper=30/30 fu_exoticore=0/36 fu_strangeore=0/32 iron=0/32', r['minedByType']
case('Фільтр зберігається після розбирання й повторного встановлення станції', ore_filter_replace)
def miner_ui():
    from lupa import lua53
    import json
    R = os.path.normpath(os.path.join(HERE, '..', 'UltimateDrones'))
    L = lua53.LuaRuntime(unpack_returned_tuples=True)
    L.execute("""SENT = {}; SLOTS = {}; TEXT = {}; SWAP = nil; self = {}
      pane = { containerEntityId = function() return 7 end }
      widget = { setText = function(n, t) TEXT[n] = t end, setItemSlotItem = function(n, it) SLOTS[n] = it end }
      player = { swapSlotItem = function() return SWAP end }
      world = { sendEntityMessage = function(id, m, a) SENT[#SENT + 1] = { m = m, a = a }
        return { finished = function() return true end, succeeded = function() return true end,
          result = function() return { fillEmpty = false, miningFilter = a and a.miningFilter or { "", "goldore" } } end } end }""")
    L.execute(open(R + '/interface/smartdrones/hub_ui.lua').read())
    G = L.globals()
    G.init(); G.update(0.1)
    first = G.SLOTS['f1'] and G.SLOTS['f1'].name
    L.execute('SWAP = { name = "ironore", count = 37 }')
    G.onFilter('f0'); G.update(0.1)
    sent = G.SENT[len(G.SENT)].a.miningFilter
    keep = G.SWAP.count
    L.execute('SWAP = nil'); G.onFilter('f1'); G.update(0.1)
    sent2 = list(G.SENT[len(G.SENT)].a.miningFilter.values())
    cfgs = [json.load(open(R + '/interface/smartdrones/%s.config' % n)) for n in ('miner16', 'miner48')]
    objs = [json.load(open(R + '/objects/smartdrone/smartdronedock%s.object' % s))['uiConfig'] for s in ('', '2', '3', '4')]
    return (first == 'goldore' and sent[1] == 'ironore' and keep == 37 and G.SLOTS['f0'].name == 'ironore'
            and sent2 == ['ironore', '', '', ''] and all('f3' in c['gui'] for c in cfgs) and all('miner' in o for o in objs)), (first, list(sent.values()), keep, sent2)
case('Вікно шахтарської станції: фантомні слоти фільтра', miner_ui)
def stations_ui():
    from lupa import lua53
    R = os.path.normpath(os.path.join(HERE, '..', 'UltimateDrones'))
    L = lua53.LuaRuntime(unpack_returned_tuples=True)
    G = L.globals(); G.MOD_ROOT = R
    L.execute("""
      self = {}; TEXT = {}; SLOTS = {}; SWAP = nil; GIVEN = {}
      LIST = {}
      local function done(r) return { finished = function() return true end, succeeded = function() return true end, result = function() return r end } end
      H = {
        smartTerm_stations = function() return LIST end,
        smartTerm_addStation = function(it) table.insert(LIST, it) return true end,
        smartTerm_removeStation = function(i, name) local it = LIST[i]; if not it or it.name ~= name then return nil end table.remove(LIST, i) OUT = it return { item = it, token = 7 } end,
        smartTerm_stationTaken = function(tok) ACK = tok return true end }
      world = { sendEntityMessage = function(id, m, a, b) return done(H[m](a, b)) end }
      pane = { sourceEntity = function() return 9 end, dismiss = function() end }
      widget = { setText = function(n, t) TEXT[n] = t end, setItemSlotItem = function(n, it) SLOTS[n] = it end }
      player = { swapSlotItem = function() return SWAP end, setSwapSlotItem = function(it) SWAP = it end, giveItem = function(it) GIVEN[#GIVEN + 1] = it end }
      root = { itemConfig = function(it) local n = type(it) == "table" and it.name or it
          if n == "dirt" then return { config = { shortdescription = "Земля" } } end
          return { config = { shortdescription = n, interactData = { filter = { n } } } } end,
        assetJson = function() return {} end }
      function require(p) local f = assert(io.open(MOD_ROOT .. p)); local s = f:read("a"); f:close(); assert(load(s, "@" .. p))() end
    """)
    L.execute(open(R + '/interface/smartdrones/stations_ui.lua').read())
    G.init(); G.update(0.1)
    for i in range(50):
        L.execute('SWAP = { name = "table%d", count = 1 }' % i); G.onSlot('s0'); G.update(0.1)
    n = len(G.LIST)
    pages = G.TEXT['page']
    L.execute('SWAP = { name = "dirt", count = 3 }'); G.onSlot('s0'); G.update(0.1)
    rejected = G.SWAP is not None and len(G.LIST) == 50 and 'Not a crafting station' in str(G.TEXT['status'])
    L.execute('SWAP = nil'); G.onNext(); G.update(0.1)
    G.onSlot('s2'); G.update(0.1); G.update(0.1)   # 2-га сторінка, 3-й слот = 48-ма станція
    took = G.SWAP.name if G.SWAP else None
    cfg = json.load(open(R + '/interface/smartdrones/stations.config'))
    ok = n == 50 and pages == '1/2' and rejected and took == 'table47' and G.ACK == 7 and len(G.LIST) == 49 and 'Stations: 49' in str(G.TEXT['count'])
    return ok, (n, pages, rejected, took, len(G.LIST), G.TEXT['count'])
case('Вікно «Станції»: 50 станцій, сторінки, додати/забрати, не-станція не береться', stations_ui)
for script, name in [('guitest.py', 'Вікно пульта (кліки, межі, збереження)'), ('modtest.py', 'Вікно модулів (слоти, обмін, рівні)'), ('buildguitest.py', 'Вікно «Будівництво» та інструмент будівника'), ('termtest.py', 'Термінал складу: список, взяти/покласти, зсипати схоже, буфер'), ('crafttest.py', 'Крафт-термінал: станції в слотах, рецепти, крафт з мережі, повний інвентар'), ('gentest.py', 'Генератор списку рецептів: .pak, патчі, FU'), ('scaletest.py', 'Масштаб спрайтів дронів з конфігу'), ('parktest.py', 'Станції: без роботи дрони ховаються й не вилітають, робота з’явилась - вилітають')]:
    def run(script=script):
        out = subprocess.run([sys.executable, script], capture_output=True, text=True).stdout
        return 'УСЕ ГАРАЗД' in out, out[-400:]
    case(name, run)

def assets():
    import json, re, glob
    R = os.path.normpath(os.path.join(HERE, '..', 'UltimateDrones'))
    bad = []
    J = lambda p: json.loads(re.sub(r'//[^\n]*', '', open(p).read()))
    items = set()
    for p in glob.glob(R + '/**/*', recursive=True):
        if p.endswith(('.back', '.activeitem', '.object', '.item')):
            items.add(J(p).get('itemName') or J(p).get('objectName'))
    vanilla = {'ironbar', 'copperbar', 'silverbar', 'goldbar', 'tungstenbar', 'moonstonebar', 'durasteelbar', 'refinedviolium'}
    for p in glob.glob(R + '/recipes/*.recipe'):
        r = J(p)
        for i in r['input'] + [r['output']]:
            if i['item'] not in items | vanilla: bad.append((p, i['item']))
    for p in glob.glob(R + '/**/*.*', recursive=True):
        if not p.endswith(('.back', '.activeitem', '.monstertype', '.statuseffect', '.animation', '.config', '.patch', '.object')): continue
        try: J(p)
        except Exception as e: bad.append((p, 'json', str(e))); continue
        txt = open(p).read()
        for ref in re.findall(r'"(/[^"<:]+\.(?:lua|png|config|animation|frames|ogg))', txt):
            if 'smart' not in ref: continue   # решта — ресурси самої гри
            if not os.path.exists(R + ref): bad.append((p, ref))
        base = os.path.dirname(p)
        for k in ('scripts',):
            pass
    for p in glob.glob(R + '/stats/effects/*/*.statuseffect') + glob.glob(R + '/items/active/*/*.activeitem'):
        for s in J(p).get('scripts', []):
            if not s.startswith('/') and not os.path.exists(os.path.join(os.path.dirname(p), s)): bad.append((p, s))
    for p in glob.glob(R + '/items/armors/backitems/*/*.back'):
        d = J(p)
        for f in (d['inventoryIcon'], d['maleFrames']):
            if not os.path.exists(os.path.join(os.path.dirname(p), f)): bad.append((p, f))
        for e in d['statusEffects']:
            if not glob.glob(R + f'/stats/effects/*/{e}.statuseffect'): bad.append((p, e))
    return not bad, bad
case('Ресурси: JSON, шляхи, рецепти, ефекти', assets)
def grids():
    import json, glob
    R = os.path.normpath(os.path.join(HERE, '..', 'UltimateDrones'))
    bad = []
    for p in glob.glob(R + '/interface/**/*.config', recursive=True):
        g = json.load(open(p)).get('gui', {})
        for n, w in g.items():
            if w.get('type') == 'itemgrid' and n not in ('itemGrid', 'itemGrid2', 'outputItemGrid'):
                bad.append((p.split('/')[-1], n))   # гра шукає колбек з такою назвою й падає
            # кнопки, слоти, поля вводу: колбек (або назва віджета) має бути зареєстрований, інакше гра падає
            cbs = set(json.load(open(p)).get('scriptWidgetCallbacks', [])) | {'close', 'clear'}
            if w.get('type') in ('button', 'itemslot', 'textbox') and w.get('callback', n) not in cbs:
                bad.append((p.split('/')[-1], n, 'callback'))
            # у слота без rightClickCallback гра шукає колбек "<callback>.right" і падає
            if w.get('type') == 'itemslot' and w.get('rightClickCallback', w.get('callback', n) + '.right') not in cbs:
                bad.append((p.split('/')[-1], n, 'rightClickCallback'))
    return not bad, bad
case('Вікна: імена itemgrid і колбеки всіх кнопок/слотів (інакше гра падає)', grids)

def object_art():
    import json, re, glob
    from PIL import Image
    R = os.path.normpath(os.path.join(HERE, '..', 'UltimateDrones')); bad = []; n = 0
    for p in glob.glob(R + '/objects/*/*.object'):
        d = json.loads(re.sub(r'//[^\n]*', '', open(p).read())); base = os.path.dirname(p); name = os.path.basename(p)
        if not os.path.exists(os.path.join(base, d['inventoryIcon'])): bad.append((name, 'icon'))
        for o in d['orientations']:
            layers = o.get('imageLayers') or [{'image': o['image']}]
            sizes = set()
            for l in layers:
                ref = l['image']; f = os.path.join(base, ref)
                if '?scale' in ref: bad.append((name, '?scale викидає пікселі малюнка')); continue
                if not os.path.exists(f): bad.append((name, ref)); continue
                s = l.get('scale', 1)
                if 'transformation' in l and l['transformation'] != [[s, 0, 0], [0, s, 0], [0, 0, 1]]: bad.append((name, 'transformation'))
                w, h = Image.open(f).size; sizes.add((w * s, h * s)); n += 1
            if len(sizes) != 1: bad.append((name, 'шари різного розміру', sizes)); continue
            if 'spaces' in o:                          # картинка має лежати в межах зайнятих тайлів
                (w, h), (px, py) = sizes.pop(), o['imagePosition']
                xs = [s[0] for s in o['spaces']]; ys = [s[1] for s in o['spaces']]
                if px < min(xs) * 8 or px + w > (max(xs) + 1) * 8 or py < min(ys) * 8 or py + h > (max(ys) + 1) * 8:
                    bad.append((name, 'картинка вилазить за тайли', px, w))
    return not bad and n > 0, bad
case('Об’єкти: картинки, шари світіння й іконки на місці, малюнок у межах своїх тайлів', object_art)

def stations_survive():
    """термінал зняли й поставили знову: станції ті самі; закрите вікно не губить станцію; знищення - на землю"""
    from lupa import lua53
    R = os.path.normpath(os.path.join(HERE, '..', 'UltimateDrones'))
    d = json.load(open(R + '/objects/smartterminal/smartcraftterminal.object'))
    L = lua53.LuaRuntime(unpack_returned_tuples=True); G = L.globals(); G.MOD_ROOT = R
    G.RETAIN = bool(d.get('retainObjectParametersInItem')); G.BUF = d['bufferSlots']
    L.execute("""
      local function copy(v) if type(v) ~= "table" then return v end local o = {} for k, x in pairs(v) do o[k] = copy(x) end return o end
      function place(item)      -- новий об'єкт з предмета: сховище порожнє, є лише параметри предмета
        PARAMS = copy(item.parameters or {}); self = {}; storage = {}; H = {}; GROUND = {}
        config = { getParameter = function(k) if PARAMS[k] ~= nil then return copy(PARAMS[k]) end
          if k == "bufferSlots" then return BUF elseif k == "retainObjectParametersInItem" then return RETAIN end end }
        object = { setConfigParameter = function(k, v) PARAMS[k] = copy(v) end }
        entity = { id = function() return 5 end, position = function() return { 0, 0 } end }
        message = { setHandler = function(n, f) H[n] = f end }
        world = { containerSize = function() return 23 end, containerItemAt = function() return nil end,
          spawnItem = function(it) GROUND[#GROUND + 1] = it end }
        function require() end
        SmartDroneTerminal = { new = function() return { cfg = {}, refresh = function() end } end }; SmartStation = {}
        assert(loadfile(MOD_ROOT .. "/objects/smartterminal/smartterminal.lua"))(); init()
      end
      function pickup(smash) die(smash); return { name = "smartcraftterminal", parameters = (RETAIN and not smash) and copy(PARAMS) or nil } end
      function names() local o = {} for _, it in ipairs(H.smartTerm_stations()) do o[#o + 1] = it.name end return table.concat(o, ",") end
      place({})
      for i = 1, 40 do H.smartTerm_addStation(nil, nil, { name = "st" .. i, count = 1, parameters = { stage = i } }) end
      local it = pickup(false); G1 = #GROUND; place(it); N1 = #H.smartTerm_stations(); S40 = H.smartTerm_stations()[40].parameters.stage
      -- забрав першу з підтвердженням
      local r = H.smartTerm_removeStation(nil, nil, 1, "st1"); H.smartTerm_stationTaken(nil, nil, r.token)
      for _ = 1, 100 do update(0.1) end; N2 = #H.smartTerm_stations()
      -- вікно закрили до відповіді: вертається
      H.smartTerm_removeStation(nil, nil, 1, "st2"); N3 = #H.smartTerm_stations()
      for _ = 1, 100 do update(0.1) end; N4 = #H.smartTerm_stations()
      -- ще раз зняв і поставив: без дублів і без забраної
      place(pickup(false)); N5 = #H.smartTerm_stations(); HAS1 = names():find("st1,") ~= nil
      -- старий термінал (станції лише у сховищі) після оновлення мода
      storage = { stations = { { name = "old", count = 1 } } }; PARAMS = {}; self = {}; init(); place(pickup(false)); OLD = names()
      pickup(true); SM = #GROUND
      -- гра не зберегла параметр: на землю
      place({}); H.smartTerm_addStation(nil, nil, { name = "x", count = 1 }); RETAIN = false; pickup(false); NR = #GROUND
    """)
    r = tuple(G[k] for k in ('N1', 'S40', 'G1', 'N2', 'N3', 'N4', 'N5', 'HAS1', 'OLD', 'SM', 'NR'))
    return r == (40, 40, 0, 39, 38, 39, 39, False, 'old', 1, 1), r
case('Крафт-термінал: станції переживають зняття й нове встановлення, закриття вікна; знищення - на землю', stations_survive)

def english():
    """основа мода - без кирилиці в текстах; українська збірка перекладає всі тексти назад"""
    sys.path.insert(0, os.path.join(HERE, '..', 'tools', 'lang'))
    import strings as S
    R = os.path.normpath(os.path.join(HERE, '..', 'UltimateDrones')); bad = []
    uk = json.load(open(os.path.join(HERE, '..', 'tools', 'lang', 'uk.json'), encoding='utf8'))
    for p in S.files(R):
        rel = os.path.relpath(p, R); t = open(p, encoding='utf8').read(); found = set()
        for line in t.split('\n'):
            for a, b in S.spans(line, p):
                s = line[a:b]; found.add(s)
                if S.CYR.search(s) and 'абвгґ' not in s.lower(): bad.append((rel, s))
        for e in uk.get(rel, {}):
            if e not in found: bad.append((rel, 'зайве в uk.json', e))
    return not bad, bad[:5]
case('Тексти: основа англійською, словник української збірки без застарілих рядків', english)

print(f'\n{sum(results)}/{len(results)} сценаріїв пройдено')
sys.exit(0 if all(results) else 1)
