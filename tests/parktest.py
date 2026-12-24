# Станції: дрони без роботи ховаються; без роботи нові не вилітають; з'явилась робота - вилітають
import os
from lupa import LuaRuntime
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'UltimateDrones')
L = LuaRuntime(unpack_returned_tuples=True)
L.execute('''
  HANDLERS, SPAWNED, NEXT = {}, {}, 100
  WORK = { smartcombatdrone = false, smartlogisticsdrone = false }
  sb = { logInfo = function() end }
  entity = { id = function() return 1 end }
  message = { setHandler = function(n, f) HANDLERS[n] = f end }
  world = { spawnMonster = function(t, p, prm) NEXT = NEXT + 1; SPAWNED[#SPAWNED + 1] = { id = NEXT, type = t, kind = prm.droneKind }; return NEXT end,
            distance = function(a, b) return { a[1] - b[1], a[2] - b[2] } end }
''')
L.execute(open(os.path.join(ROOT, 'scripts/smartdrone/home.lua')).read())
L.execute('''
  H = SmartDroneHome.new({ mode = "dock", getPos = function() return {0, 0} end, scanOre = false,
    kinds = { { type = "smartcombatdrone", count = 3, config = {} }, { type = "smartlogisticsdrone", count = 2, config = {} } },
    hasWork = function(t) return WORK[t] end, parkConfig = { checkInterval = 1.0 } })
  function run(sec)
    for i = 1, math.floor(sec * 10) do
      H:update(0.1)
      for _, d in ipairs(SPAWNED) do if not d.gone then
        if not d.reg then d.reg = HANDLERS.smartDrone_ping(nil, nil, d.id, d.kind) else HANDLERS.smartDrone_ping(nil, nil, d.id, d.kind) end
      end end
    end
  end
  function alive(t) local n = 0; for id, d in pairs(H.drones) do if not t or H.kinds[d.kind].type == t then n = n + 1 end end; return n end
  function park(t) local n = 0
    for _, d in ipairs(SPAWNED) do if not d.gone and H.drones[d.id] and H.kinds[d.kind].type == t then
      if HANDLERS.smartDrone_park(nil, nil, d.id) then d.gone = true; n = n + 1 end end end
    return n end
''')
g = L.globals()
res = {}
g.run(10); res['noWork'] = g.alive()
g.WORK['smartcombatdrone'] = True; g.run(10); res['enemy'] = (g.alive('smartcombatdrone'), g.alive('smartlogisticsdrone'))
res['parkRefused'] = g.park('smartcombatdrone')
g.WORK['smartcombatdrone'] = False; g.run(2); res['parked'] = g.park('smartcombatdrone'); g.run(10)
res['afterPark'] = g.alive()
g.WORK['smartlogisticsdrone'] = True; g.run(10); res['sortWork'] = (g.alive('smartcombatdrone'), g.alive('smartlogisticsdrone'))
print(res)
ok = res == {'noWork': 0, 'enemy': (3, 0), 'parkRefused': 0, 'parked': 3, 'afterPark': 0, 'sortWork': (0, 2)}
print('УСЕ ГАРАЗД' if ok else 'FAIL')
