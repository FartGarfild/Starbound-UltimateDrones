#!/usr/bin/env python3
"""Ultimate Drones — усі імітації одним запуском.
Потрібно: Python 3 і lupa (pip install lupa). Запуск: python3 tests/run_tests.py
Кожен сценарій ганяє справжні Lua-скрипти мода на імітованому API Starbound."""
import os, sys, subprocess, contextlib, io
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
    return (r['minedInRadius'] == r['oresInRadius'] and r['unloads'] == 0 and r['oreInStorage'] == 2 * r['oresInRadius']), r
case('Шахтарська станція I (радіус 300, модель завантаження світу)', dock1)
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
    return (r['inAlive'] == 0 and r['critterHits'] == 0 and r['badShots'] == 0 and r['dropsLeftOnGround'] == 0
            and r['aliveAfterHomeGone'] == 0), r
case('Бойова станція II: без пострілів зі стін, увесь дроп зібрано', lambda: combat('dock', 'smartcombatdock2', 150))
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
    return (r['modulesEnd'] == 'jumpboostaugment,nofalldamage,resistanceaugment' and r['modulesAfterUnequip'] == '-'), r
case('Модулі рюкзака: ефекти без дублів, знімаються з рюкзаком', modules)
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
            and r['unloadedDrones'] == 0 and r['LOOP'] == 'copperore=157'), r
case('Логістична станція: далека шахта -> склад, без втрат', transport)
def transport_fill():
    r, errs = runtr('fill', 300)
    return (sorted([r['E1'], r['E2'], r['E3']]) == ['fish=9', 'gem=1', 'weirdthing=5'] and r['lost'] == 0), r
case('Логістична станція: порожні скрині по одному типу', transport_fill)
def gone():
    r, errs = runtr('removeSource', 150)
    return '701,100' not in r['sourceRegistry'], r
case('Логістична станція: зниклий маркер «Звідки» прибирається', gone)
for script, name in [('guitest.py', 'Вікно пульта (кліки, межі, збереження)'), ('modtest.py', 'Вікно модулів (слоти, обмін, рівні)')]:
    def run(script=script):
        out = subprocess.run([sys.executable, script], capture_output=True, text=True).stdout
        return 'УСЕ ГАРАЗД' in out, out[-400:]
    case(name, run)

print(f'\n{sum(results)}/{len(results)} сценаріїв пройдено')
sys.exit(0 if all(results) else 1)
