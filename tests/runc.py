import os
MOD_ROOT = os.environ.get('MOD_ROOT') or os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'SmartMiningDrones'))
os.chdir(os.path.dirname(os.path.abspath(__file__)))
import json, time, sys
from lupa import lua53
R=MOD_ROOT
def runc(mode, n, secs):
    L = lua53.LuaRuntime(unpack_returned_tuples=True)
    sfx = "" if n==1 else str(n)
    if mode=='dock': cfg=json.load(open(f'{R}/objects/smartcombat/smartcombatdock{sfx}.object'))
    else: cfg=json.load(open(f'{R}/stats/effects/smartcombatpack/smartcombatpack{sfx}.statuseffect'))['effectConfig']
    f = L.eval('function(src, root, mode, cfg, s) return load(src, "@sim_combat.lua")(root, mode, cfg, s) end')
    r = dict(f(open('sim_combat.lua').read(), R, mode, L.table_from(cfg, recursive=True), secs))
    print(mode, 'T%d'%n, r, flush=True)
if __name__=='__main__':
    for mode in ['dock','owner']:
        for n in [1,2,4]: runc(mode,n,120)
