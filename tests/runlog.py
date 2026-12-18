import os
MOD_ROOT = os.environ.get('MOD_ROOT') or os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'SmartMiningDrones'))
os.chdir(os.path.dirname(os.path.abspath(__file__)))
import json, re
from lupa import lua53
R=MOD_ROOT
def central(): return json.loads(re.sub(r'//[^\n]*','',open(R+'/smartdrones.config').read()))
def runlog(scenario, secs):
    L = lua53.LuaRuntime(unpack_returned_tuples=True)
    L.globals().ASSET_JSON = lambda p: L.table_from(central(), recursive=True)
    f = L.eval('function(src, root, sc, s) return load(src, "@sim_logistics.lua")(root, sc, s) end')
    r = dict(f(open('sim_logistics.lua').read(), R, scenario, secs))
    logs=[l for l in L.globals().LOGS.values() if 'ERR' in l or 'self-destruct' in l]
    return r, logs
