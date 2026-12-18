local ROOT, MODE, CFG, SECONDS = ...
local W, GROUND = 600, 150
local HX, HY = 300, 150
local solid = {}
local function K(x, y) return x .. "," .. y end
local function wrapx(x) return x % W end
for x = 0, W - 1 do for y = 0, GROUND - 1 do solid[K(x, y)] = true end end
-- печера під землею: порожнина 6x4
for x = HX - 10, HX - 5 do for y = GROUND - 8, GROUND - 5 do solid[K(x, y)] = nil end end
-- стіна-укриття над землею
for y = GROUND, GROUND + 6 do solid[K(HX + 12, y)] = true end

local entities, nextId = {}, 1
local function newEntity(e) e.id = nextId; nextId = nextId + 1; entities[e.id] = e; return e end
local function dist(a, b)
  local dx = a[1] - b[1]
  if dx > W / 2 then dx = dx - W elseif dx < -W / 2 then dx = dx + W end
  return { dx, a[2] - b[2] }
end
local function len(v) return math.sqrt(v[1]^2 + v[2]^2) end
local function isSolid(p) return solid[K(wrapx(math.floor(p[1])), math.floor(p[2]))] == true end

local radius = CFG.droneConfig.workRadius
math.randomseed(7)
local mobs = {}
local function mob(kind, x, y, hp, tag)
  local e = newEntity({ kind = "mob", aggressive = (kind == "enemy"), pos = { x, y }, hp = hp, maxhp = hp, tag = tag, home = { x, y } })
  mobs[#mobs + 1] = e; return e
end
for i = 1, 8 do mob("enemy", HX + math.random(-radius + 4, radius - 4), GROUND + math.random(1, 5), 200, "in") end
for i = 1, 4 do mob("critter", HX + math.random(-radius + 4, radius - 4), GROUND + 1, 50, "critter") end
mob("enemy", HX + radius + 25, GROUND + 2, 200, "out")
mob("enemy", HX + 14, GROUND + 1, 200, "wall")
mob("enemy", HX - 7.5, GROUND - 7.5, 200, "cave")   -- за стіною x=HX+12 від дому

TICK, PENDING = 0, {}
local current
local shots, hitsCritter = 0, 0
local badShots = 0
local DROPS_SPAWNED = 0
local CONTAINER, INVENTORY = {}, {}
sb = { logInfo = function(f, ...) LOGS[#LOGS + 1] = string.format(f, ...) end }
LOGS = {}
world = {
  xwrap = function(x) return wrapx(x) end,
  distance = dist,
  entityExists = function(id) return id ~= nil and entities[id] ~= nil end,
  entityPosition = function(id) local e = entities[id]; return e and { e.pos[1], e.pos[2] } or nil end,
  monsterQuery = function(p, r)
    local out = {}
    for id, e in pairs(entities) do
      if (e.kind == "mob" or e.kind == "monster") and len(dist(e.pos, p)) <= r then out[#out + 1] = id end
    end
    return out
  end,
  entityAggressive = function(id) local e = entities[id]; return e ~= nil and e.aggressive == true end,
  entityCanDamage = function(a, b) local e = entities[b]; return e ~= nil and e.kind == "mob" end,
  threatLevel = function() return 1 end,
  pointTileCollision = function(p) return isSolid(p) end,
  monsterType = function(id) local e = entities[id]; if not e then return nil end; return e.kind == "monster" and "smartcombatdrone" or "testmob" end,
  entityHealth = function(id) local e = entities[id]; if e and e.hp then return { e.hp, e.maxhp } end return nil end,
  itemDropQuery = function(p, r)
    local out = {}
    for id, e in pairs(entities) do if e.kind == "itemdrop" and len(dist(e.pos, p)) <= r then out[#out + 1] = id end end
    return out
  end,
  takeItemDrop = function(id) local e = entities[id]
    if e and e.kind == "itemdrop" and e.age >= 0.1 then entities[id] = nil; return e.item end end,
  spawnItem = function(item, pos) newEntity({ kind = "itemdrop", pos = { pos[1], pos[2] }, item = item, age = 0 }) end,
  containerAddItems = function(id, item) CONTAINER[item.name] = (CONTAINER[item.name] or 0) + item.count; return nil end,
  lineTileCollision = function(a, b)
    local d = dist(b, a); local n = math.ceil(len(d) * 4)
    for i = 1, n do if isSolid({ a[1] + d[1] * i / n, a[2] + d[2] * i / n }) then return true end end
    return false
  end,
  spawnProjectile = function(ptype, pos, src, dir, track, params)
    shots = shots + 1
    if isSolid(pos) then badShots = badShots + 1 end
    newEntity({ kind = "proj", pos = { pos[1], pos[2] }, vel = { dir[1] * params.speed, dir[2] * params.speed }, power = params.power, life = params.timeToLive or 2 })
  end,
  spawnMonster = function(_, pos, params) SPAWN_DRONE(pos, params); return nil end,
  sendEntityMessage = function(id, name, ...)
    local pr = { _done = false, _ok = false, _at = TICK + 2 }
    function pr:finished() return self._done end
    function pr:succeeded() return self._ok end
    function pr:result() return self._res end
    PENDING[#PENDING + 1] = { pr = pr, id = id, name = name, args = { ... } }
    return pr
  end,
}
root = { assetJson = function(p) return ASSET_JSON(p) end,  evalFunction = function(n, l) return 1.0 end }

local function loadInto(path, env)
  local f = assert(io.open(ROOT .. path)); local src = f:read("a"); f:close()
  assert(load(src, "@" .. path, "t", env))()
end
local function makeEnv(e, params)
  local env = setmetatable({}, { __index = _G })
  env.self = {}
  env.require = function(path) env.__req = env.__req or {}
    if not env.__req[path] then env.__req[path] = true; loadInto(path, env) end end
  env.config = { getParameter = function(k, def) local v = params[k]; if v == nil then return def end return v end }
  env.entity = { id = function() return e.id end, position = function() return { e.pos[1], e.pos[2] } end }
  env.mcontroller = { position = function() return { e.pos[1], e.pos[2] } end,
    controlApproachVelocity = function(v, f) e.ctrl = v; e.force = f end,
    velocity = function() return e.vel and { e.vel[1], e.vel[2] } or { 0, 0 } end }
  env.monster = { setDamageTeam = function() end, setAggressive = function() end, setDamageOnTouch = function() end }
  env.status = { setResource = function() end }
  env.effect = { addStatModifierGroup = function(g) STAT_GROUPS = STAT_GROUPS or {}; STAT_GROUPS[#STAT_GROUPS + 1] = g; ADDED_STATS = (ADDED_STATS or 0) + #g; LAST_GROUP = g; return #STAT_GROUPS end, removeStatModifierGroup = function(id) STAT_GROUPS[id] = nil; REMOVED_GROUPS = (REMOVED_GROUPS or 0) + 1 end }
  env.message = { setHandler = function(n, f) e.handlers = e.handlers or {}; e.handlers[n] = f end }
  return env
end
local function call(e, fname, ...)
  local prev = current; current = e
  local r = e.env[fname](...)
  current = prev
  return r
end

local drones = {}
function SPAWN_DRONE(pos, params)
  local d = newEntity({ kind = "monster", pos = { pos[1], pos[2] }, vel = { 0, 0 } })
  d.env = makeEnv(d, params)
  loadInto("/monsters/smartcombat/smartcombatdrone.lua", d.env)
  call(d, "init")
  drones[#drones + 1] = d
end

local home
if MODE == "dock" then
  home = newEntity({ kind = "object", pos = { HX, HY } })
  home.env = makeEnv(home, CFG)
  loadInto("/objects/smartcombat/smartcombatdock.lua", home.env)
else
  home = newEntity({ kind = "player", pos = { HX, HY + 1 } })
  home.env = makeEnv(home, CFG)
  loadInto("/stats/effects/smartcombatpack/smartcombatpack.lua", home.env)
  local genv = makeEnv(home, {})
  genv.player = { giveItem = function(it) INVENTORY[it.name] = (INVENTORY[it.name] or 0) + (it.count or 1) end,
    getProperty = function(k) return PLAYER_PROPS and PLAYER_PROPS[k] end,
    equippedItem = function() return EQUIPPED_BACK end }
  loadInto("/scripts/smartdrone/playergive.lua", genv)
  local prev = current; current = home; genv.init(); current = prev
end
call(home, "init")

local dt, homeAcc = 1 / 60, 0
local function step()
  TICK = TICK + 1
  local keep = {}
  for _, m in ipairs(PENDING) do
    if TICK >= m.pr._at then
      local e = entities[m.id]; local h = e and e.handlers and e.handlers[m.name]
      if h then local prev = current; current = e; m.pr._res = h(m.name, false, table.unpack(m.args)); m.pr._ok = true; current = prev end
      m.pr._done = true
    else keep[#keep + 1] = m end
  end
  PENDING = keep
  if entities[home.id] then
    homeAcc = homeAcc + dt
    if homeAcc >= 10 / 60 then call(home, "update", homeAcc); homeAcc = 0 end
  end
  for _, e in pairs(entities) do if e.kind == "itemdrop" then e.age = e.age + dt end end
  -- монстри повільно бродять
  for _, m in ipairs(mobs) do if entities[m.id] then
    m.pos[1] = m.home[1] + math.sin(TICK / 90 + m.id) * 2
  end end
  -- кулі
  for id, p in pairs(entities) do if p.kind == "proj" then
    local sub = 4
    for _ = 1, sub do
      p.pos[1] = p.pos[1] + p.vel[1] * dt / sub; p.pos[2] = p.pos[2] + p.vel[2] * dt / sub
      if isSolid(p.pos) then entities[id] = nil break end
      local hit
      for _, m in ipairs(mobs) do if entities[m.id] and len(dist(m.pos, p.pos)) < 1.0 then hit = m break end end
      if hit then
        hit.hp = hit.hp - p.power
        if hit.tag == "critter" then hitsCritter = hitsCritter + 1 end
        if hit.hp <= 0 then
          entities[hit.id] = nil
          if hit.aggressive then
            DROPS_SPAWNED = DROPS_SPAWNED + 1
            newEntity({ kind = "itemdrop", pos = { hit.pos[1], hit.pos[2] }, item = { name = "money", count = 10 }, age = 0 })
            newEntity({ kind = "itemdrop", pos = { hit.pos[1] + 0.3, hit.pos[2] }, item = { name = "monsterdrop", count = 1 }, age = 0 })
          end
        end
        entities[id] = nil break
      end
    end
    if entities[id] then p.life = p.life - dt; if p.life <= 0 then entities[id] = nil end end
  end end
  for _, d in ipairs(drones) do if entities[d.id] then
    call(d, "update", dt)
    local v = d.ctrl or { 0, 0 }; local mx = (d.force or 0) * dt
    for i = 1, 2 do local dv = v[i] - d.vel[i]; dv = math.max(-mx, math.min(mx, dv)); d.vel[i] = d.vel[i] + dv end
    d.pos[1] = wrapx(d.pos[1] + d.vel[1] * dt); d.pos[2] = d.pos[2] + d.vel[2] * dt
    if d.env.shouldDie() then call(d, "die"); entities[d.id] = nil end
  end end
end

local killT
for t = 1, SECONDS * 60 do
  step()
  if not killT then
    local left = 0
    for _, m in ipairs(mobs) do if (m.tag == "in" or m.tag == "wall" or m.tag == "cave") and entities[m.id] then left = left + 1 end end
    if left == 0 then killT = t / 60 end
  end
end
local R = { shots = shots, badShots = badShots, critterHits = hitsCritter, allInKilledAt = killT or -1, kills = DROPS_SPAWNED }
local store = (MODE == "dock") and CONTAINER or INVENTORY
R.pixels = store.money or 0
R.monsterdrop = store.monsterdrop or 0
local onGround = 0; for _, e in pairs(entities) do if e.kind == "itemdrop" then onGround = onGround + e.item.count end end
R.dropsLeftOnGround = onGround
local c = { inAlive = 0, inTotal = 0, wallAlive = 0, outAlive = 0, critterAlive = 0 }
for _, m in ipairs(mobs) do
  local alive = entities[m.id] ~= nil
  if m.tag == "in" then c.inTotal = c.inTotal + 1; if alive then c.inAlive = c.inAlive + 1 end
  elseif m.tag == "wall" then if alive then c.wallAlive = c.wallAlive + 1 end
  elseif m.tag == "cave" then if alive then c.caveAlive = (c.caveAlive or 0) + 1 end
  elseif m.tag == "out" then if alive then c.outAlive = c.outAlive + 1 end
  elseif m.tag == "critter" then if alive then c.critterAlive = c.critterAlive + 1 end end
end
for k, v in pairs(c) do R[k] = v end
local alive = 0; for _, d in ipairs(drones) do if entities[d.id] then alive = alive + 1 end end
R.drones = alive
if MODE == "dock" then call(home, "die") else call(home, "uninit") end
entities[home.id] = nil
for _ = 1, 60 * 6 do step() end
local left = 0; for _, d in ipairs(drones) do if entities[d.id] then left = left + 1 end end
R.aliveAfterHomeGone = left
return R
