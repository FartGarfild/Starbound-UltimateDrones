import os
MOD_ROOT = os.environ.get('MOD_ROOT') or os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'SmartMiningDrones'))
os.chdir(os.path.dirname(os.path.abspath(__file__)))
import json, re, time
from lupa import lua53
def central(root):
    c=json.loads(re.sub(r'//[^\n]*','',open(root+'/smartdrones.config').read()))
    c['logistics']['enabled']=False   # логістика перевіряється окремо (sim_logistics)
    return c
def sim(simfile, mode, key, secs, root=MOD_ROOT, W=None, extra='', keys=None, label=''):
    C=central(root); t=C['tiers'][key]
    L = lua53.LuaRuntime(unpack_returned_tuples=True)
    L.execute((f'SIM_W = {W}; ' if W else '') + 'NO_GIVE = false; LOADED_R = 60; TILE_R = 150; ' + extra)
    L.globals().ASSET_JSON = lambda p: L.table_from(central(root), recursive=True)
    cfg={'tierKey':key}
    if 'kinds' in t: cfg['kinds']=[{'config':k['drone']} for k in t['kinds']]
    else: cfg['droneConfig']=t['drone']
    f = L.eval('function(src, root, mode, cfg, s) return load(src, "@'+simfile+'")(root, mode, cfg, s) end')
    t0=time.time()
    r = dict(f(open(simfile).read(), root, mode, L.table_from(cfg, recursive=True), secs))
    sg = L.globals().STAT_GROUPS
    r['statGroups'] = sum(len(list(g.values())) for g in sg.values()) if sg else 0
    out = {k:(round(r[k],1) if isinstance(r.get(k),float) else r.get(k)) for k in (keys or r.keys()) if k in r}
    print(label or f'{mode} {key}', out, '%.0fs'%(time.time()-t0), flush=True)
    return r
M=['spawned','oresInRadius','minedInRadius','minedOutside','protectedMined','dupes','oreInStorage','oreInInventory','unloads','aliveAfterHomeGone','statGroups']
C=['drones','kills','inAlive','caveAlive','critterHits','badShots','pixels','dropsLeftOnGround','aliveAfterHomeGone','statGroups']
CO=['miners','fighters','enemiesAlive','critterHits','oresInRadius','minedInRadius','oreInInventory','dupes','aliveAfterHomeGone','statGroups']
