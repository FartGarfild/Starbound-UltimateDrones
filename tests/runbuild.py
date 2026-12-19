import os
MOD_ROOT = os.environ.get('MOD_ROOT') or os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'UltimateDrones'))
os.chdir(os.path.dirname(os.path.abspath(__file__)))
import json, re
from lupa import lua53
R = MOD_ROOT
def asset(p):
    t = open(R + p).read()
    return json.loads(re.sub(r'//[^\n]*', '', t))
def runbuild(scenario, secs, tier='smartbuilderpack2'):
    L = lua53.LuaRuntime(unpack_returned_tuples=True)
    L.globals().ASSET_JSON = lambda p: L.table_from(asset(p), recursive=True)
    f = L.eval('function(src, root, sc, s, t) return load(src, "@sim_build.lua")(root, sc, s, t) end')
    r = dict(f(open('sim_build.lua').read(), R, scenario, secs, tier))
    logs = [l for l in L.globals().LOGS.values() if 'ERR' in l or 'self-destruct' in l]
    return r, logs
if __name__ == '__main__':
    import sys
    for sc in (sys.argv[1:] or ['room', 'layers', 'shortage', 'floating', 'notblock', 'stop']):
        r, logs = runbuild(sc, 120)
        print(sc, json.dumps(r, ensure_ascii=False, sort_keys=True), logs[:5])
