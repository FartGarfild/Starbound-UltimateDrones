# Сон дронів рюкзаків: комбо-рюкзак (ховаються) і таргани-будівельники (текіла)
import os, json
os.chdir(os.path.dirname(os.path.abspath(__file__)))
def load(fn):
    ns = {'__file__': os.path.abspath(fn)}
    exec(open(fn).read().split('\nif __name__')[0], ns); return ns
sim = load('runall.py')['sim']
def combo_idle():
    # сон через 1 хв; рух на 70 с; знову сон; шкода на 200 с
    ev = [dict(at=s*60, trace=n) for s, n in [(50, 'awake'), (65, 'asleep'), (75, 'woke'), (140, 'asleep2'), (205, 'hurt')]]
    ev += [dict(at=70*60, move=5), dict(at=200*60, hurt=10)]
    lua = 'PLAYER_PROPS = { smartdrones_settings = { pack = { idleMinutes = 1 } } }; IDLE_EVENTS = {' + ','.join(
        '{' + ','.join(f'{k}={json.dumps(v)}' for k, v in e.items()) + '}' for e in ev) + '}'
    r = sim('sim_combo.lua', 'combo', 'smartcombopack2', 215, extra=lua, keys=['idle','miners','fighters','oreInInventory'])
    return r
if __name__ == '__main__':
    print(combo_idle())
