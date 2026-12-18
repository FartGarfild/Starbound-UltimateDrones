import os
MOD_ROOT = os.environ.get('MOD_ROOT') or os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'SmartMiningDrones'))
os.chdir(os.path.dirname(os.path.abspath(__file__)))
import json, re
from lupa import lua53
R=MOD_ROOT
def central(over=None):
    c=json.loads(re.sub(r'//[^\n]*','',open(R+'/smartdrones.config').read()))
    if over: over(c)
    return c
def runtr(scenario, secs, over=None):
    L = lua53.LuaRuntime(unpack_returned_tuples=True)
    L.globals().ASSET_JSON = lambda p: L.table_from(central(over), recursive=True)
    f = L.eval('function(src, root, sc, s) return load(src, "@sim_transport.lua")(root, sc, s) end')
    r = dict(f(open('sim_transport.lua').read(), R, scenario, secs))
    errs=[l for l in L.globals().LOGS.values() if 'ERR' in l]
    return r, errs
