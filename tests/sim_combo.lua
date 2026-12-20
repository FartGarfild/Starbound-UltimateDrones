-- Імітація для рівнів: MODE = "dock"|"owner", CFG = effect/object config (таблиця), SECONDS
local ROOT, MODE, CFG, SECONDS = ...
local W, GROUND = SIM_W or 600, 150
local HX, HY = math.floor((SIM_W or 600) / 2), 150
local tiles = {}
local function K(x, y) return x .. "," .. y end
local function wrapx(x) return x % W end
for x = 0, W - 1 do for y = 0, GROUND - 1 do tiles[K(x, y)] = { mat = "cobblestone", dmg = 0 } end end
for x = 0, W - 1 do tiles[K(x, GROUND - 1)].mod = "grass" end

math.randomseed(42)
local modNames = { "iron", "copper", "fu_exoticore", "fu_strangeore" }
local modConfigs = { iron = { itemDrop = "ironore" }, copper = { itemDrop = "copperore" },
  fu_exoticore = { itemDrop = "exoticore" }, fu_strangeore = { itemDrop = "strangeore" }, grass = {} }
local ores = {}
local radius = CFG.droneConfig and CFG.droneConfig.workRadius or CFG.kinds[1].config.workRadius
for i = 1, 150 do
  local x, y
  repeat
    x = HX + math.random(-radius - 20, radius + 20); y = HY - math.random(2, radius + 20)
  until y >= 0 and not tiles[K(x, y)].mod
  tiles[K(x, y)].mod = modNames[(i % 4) + 1]
  ores[#ores + 1] = { x, y }
end
local protected = {}
for i = 1, 5 do protected[K(ores[i][1], ores[i][2])] = true end

local entities, nextId = {}, 1
local function newEntity(e) e.id = nextId; nextId = nextId + 1; entities[e.id] = e; return e end
local function tileAt(p) return tiles[K(wrapx(math.floor(p[1])), math.floor(p[2]))] end
local function dist(a, b)
  local dx = a[1] - b[1]
  if dx > W / 2 then dx = dx - W elseif dx < -W / 2 then dx = dx + W end
  return { dx, a[2] - b[2] }
end
local function len(v) return math.sqrt(v[1]^2 + v[2]^2) end

TICK, PENDING = 0, {}
local damagedBy = {}   -- tile -> set of drone ids
local dupes = 0
LAST_BREAK = 0
SIM_T = 0
local current

world = {
  xwrap = function(x) return wrapx(x) end,
  material = function(p) local t = tileAt(p); return t and t.mat or false end,
  mod = function(p) local t = tileAt(p); return t and t.mod or nil end,
  isTileProtected = function(p) return protected[K(wrapx(math.floor(p[1])), math.floor(p[2]))] == true end,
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
  lineTileCollision = function(a, b)
    local d = dist(b, a); local n = math.ceil(len(d) * 4)
    for i = 1, n do if tileAt({ a[1] + d[1] * i / n, a[2] + d[2] * i / n }) then return true end end
    return false
  end,
  spawnProjectile = function(ptype, pos, src, dir, track, params)
    SHOTS = SHOTS + 1
    newEntity({ kind = "proj", pos = { pos[1], pos[2] }, vel = { dir[1] * params.speed, dir[2] * params.speed }, power = params.power, life = params.timeToLive or 2 })
  end,
  damageTiles = function(list, layer, src, dt, amount)
    for _, p in ipairs(list) do
      local key = K(wrapx(p[1]), p[2]); local t = tiles[key]
      if t then
        damagedBy[key] = damagedBy[key] or {}
        damagedBy[key][current.id] = true
        t.dmg = t.dmg + amount
        if t.dmg >= 4 then
          local n = 0; for _ in pairs(damagedBy[key]) do n = n + 1 end
          if n > 1 then dupes = dupes + 1 end
          local drops = { { name = t.mat, count = 1 } }
          if t.mod and modConfigs[t.mod] and modConfigs[t.mod].itemDrop then
            drops[#drops + 1] = { name = modConfigs[t.mod].itemDrop, count = 2 } end
          tiles[key] = nil
          if t.mod then LAST_BREAK = SIM_T end
          for _, it in ipairs(drops) do newEntity({ kind = "itemdrop", pos = { p[1] + 0.5, p[2] + 0.5 }, item = it, age = 0 }) end
        end
      end
    end
  end,
  itemDropQuery = function(p, r)
    local out = {}
    for id, e in pairs(entities) do if e.kind == "itemdrop" and len(dist(e.pos, p)) <= r then out[#out + 1] = id end end
    return out
  end,
  takeItemDrop = function(id) local e = entities[id]
    if e and e.kind == "itemdrop" and e.age >= 0.1 then entities[id] = nil; return e.item end end,
  entityType = function(id) local e = entities[id]; return e and (e.kind == "player" and "player" or e.kind) or nil end,
  playerQuery = function(p, r)
    local out = {}
    for id, e in pairs(entities) do if e.kind == "player" and len(dist(e.pos, p)) <= r then out[#out + 1] = id end end
    return out
  end,
  spawnItem = function(item, pos) newEntity({ kind = "itemdrop", pos = { pos[1], pos[2] }, item = item, age = 0 }) end,
  containerAddItems = function(id, item) local e = entities[id]
    e.container[item.name] = (e.container[item.name] or 0) + item.count; return nil end,
  spawnMonster = function(mtype, pos, params) SPAWN_DRONE(pos, params, mtype); return nil end,
  sendEntityMessage = function(id, name, ...)
    local pr = { _done = false, _ok = false, _at = TICK + 2 }
    function pr:finished() return self._done end
    function pr:succeeded() return self._ok end
    function pr:result() return self._res end
    PENDING[#PENDING + 1] = { pr = pr, id = id, name = name, args = { ... } }
    return pr
  end,
}
sb = { logInfo = function(f, ...) LOGS[#LOGS+1] = string.format(f, ...) end }
LOGS = {}
SHOTS = 0
root = { assetJson = function(p) return ASSET_JSON(p) end,  evalFunction = function() return 1 end, modConfig = function(n) local c = modConfigs[n]; if not c then error("no mod") end return { config = c } end }

local function loadInto(path, env)
  local f = assert(io.open(ROOT .. path)); local src = f:read("a"); f:close()
  assert(load(src, "@" .. path, "t", env))()
end
local function makeEnv(e, params)
  local env = setmetatable({}, { __index = _G })
  env.self = {}
  env.require = function(path) if not env.__req then env.__req = {} end
    if not env.__req[path] then env.__req[path] = true; loadInto(path, env) end end
  env.config = { getParameter = function(k, def) local v = params[k]; if v == nil then return def end return v end }
  env.entity = { id = function() return e.id end, position = function() return { e.pos[1], e.pos[2] } end }
  env.mcontroller = { position = function() return { e.pos[1], e.pos[2] } end,
    controlApproachVelocity = function(v, f) e.ctrl = v; e.force = f end,
    velocity = function() return e.vel and { e.vel[1], e.vel[2] } or { 0, 0 } end }
  env.monster = { setDamageTeam = function() end, setAggressive = function() end, setDamageOnTouch = function() end }
  env.status = { setResource = function(n, v) end, resource = function(n) return PLAYER_HP or 100 end }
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
function SPAWN_DRONE(pos, params, mtype)
  local d = newEntity({ kind = "monster", pos = { pos[1], pos[2] }, vel = { 0, 0 }, mtype = mtype })
  d.env = makeEnv(d, params)
  if mtype == "smartcombatdrone" then loadInto("/monsters/smartcombat/smartcombatdrone.lua", d.env)
  else loadInto("/monsters/smartdrone/smartminingdrone.lua", d.env) end
  call(d, "init")
  drones[#drones + 1] = d
end

local home
if MODE == "dock" then
  home = newEntity({ kind = "object", pos = { HX, HY }, container = {} })
  home.env = makeEnv(home, CFG)
  loadInto("/objects/smartdrone/smartdronedock.lua", home.env)
else
  home = newEntity({ kind = "player", pos = { HX, HY + 1 } })
  home.env = makeEnv(home, CFG)
  loadInto(MODE == "combo" and "/stats/effects/smartcombopack/smartcombopack.lua" or "/stats/effects/smartdronepack/smartdronepack.lua", home.env)
  INVENTORY = {}
  if not NO_GIVE then
    local genv = makeEnv(home, {})
    genv.player = { giveItem = function(it) INVENTORY[it.name] = (INVENTORY[it.name] or 0) + (it.count or 1) end,
      getProperty = function(k) return PLAYER_PROPS and PLAYER_PROPS[k] end,
      setProperty = function(k, v) PLAYER_PROPS = PLAYER_PROPS or {}; PLAYER_PROPS[k] = v end,
    equippedItem = function() return EQUIPPED_BACK end }
    loadInto("/scripts/smartdrone/playergive.lua", genv)
    local prev = current; current = home; genv.init(); current = prev
  end
end
call(home, "init")

MOBS = {}
local function mob(aggr, x, y, hp, tag)
  local e = newEntity({ kind = "mob", aggressive = aggr, pos = { x, y }, hp = hp, tag = tag, home = { x, y } })
  MOBS[#MOBS + 1] = e
end
if MODE == "combo" then
  for i = 1, 6 do mob(true, HX + math.random(-radius + 4, radius - 4), GROUND + math.random(1, 5), 200, "in") end
  for i = 1, 3 do mob(false, HX + math.random(-radius + 4, radius - 4), GROUND + 1, 50, "critter") end
end
local dt = 1 / 60
local homeAcc = 0
local maxAlive = 0
for tick = 1, SECONDS * 60 do
  TICK = tick
  SIM_T = tick / 60
  local keep = {}
  for _, m in ipairs(PENDING) do
    if TICK >= m.pr._at then
      local e = entities[m.id]
      local h = e and e.handlers and e.handlers[m.name]
      if h then
        local prev = current; current = e
        m.pr._res = h(m.name, false, table.unpack(m.args)); m.pr._ok = true
        current = prev
      end
      m.pr._done = true
    else keep[#keep + 1] = m end
  end
  PENDING = keep
  for _, e in pairs(entities) do if e.kind == "itemdrop" then e.age = e.age + dt end end
  for id, p in pairs(entities) do if p.kind == "proj" then
    for _ = 1, 4 do
      p.pos[1] = p.pos[1] + p.vel[1] * dt / 4; p.pos[2] = p.pos[2] + p.vel[2] * dt / 4
      if tileAt(p.pos) then entities[id] = nil break end
      local hit
      for _, m in ipairs(MOBS) do if entities[m.id] and len(dist(m.pos, p.pos)) < 1.0 then hit = m break end end
      if hit then hit.hp = hit.hp - p.power; if hit.tag == "critter" then CRITTER_HITS = (CRITTER_HITS or 0) + 1 end
        if hit.hp <= 0 then entities[hit.id] = nil end; entities[id] = nil break end
    end
    if entities[id] then p.life = p.life - dt; if p.life <= 0 then entities[id] = nil end end
  end end
  homeAcc = homeAcc + dt
  if homeAcc >= 10 / 60 then call(home, "update", homeAcc); homeAcc = 0 end
  local alive = 0
  for _, d in ipairs(drones) do
    if entities[d.id] then
      alive = alive + 1
      call(d, "update", dt)
      local v = d.ctrl or { 0, 0 }; local mx = (d.force or 0) * dt
      for i = 1, 2 do local dv = v[i] - d.vel[i]; dv = math.max(-mx, math.min(mx, dv)); d.vel[i] = d.vel[i] + dv end
      d.pos[1] = wrapx(d.pos[1] + d.vel[1] * dt); d.pos[2] = d.pos[2] + d.vel[2] * dt
      if d.env.shouldDie() then call(d, "die"); entities[d.id] = nil end
    end
  end
  if alive > maxAlive then maxAlive = alive end
  -- події для перевірки сну: рух гравця, шкода, запис кількості дронів
  if IDLE_EVENTS then
    for _, ev in ipairs(IDLE_EVENTS) do
      if ev.at == tick then
        if ev.move then home.pos[1] = home.pos[1] + ev.move end
        if ev.hurt then PLAYER_HP = (PLAYER_HP or 100) - ev.hurt end
        if ev.trace then IDLE_TRACE = IDLE_TRACE or {}; IDLE_TRACE[ev.trace] = alive end
      end
    end
  end
end

local types = {}
for _, d in ipairs(drones) do if entities[d.id] then types[d.mtype] = (types[d.mtype] or 0) + 1 end end
local enemiesAlive, critAlive = 0, 0
for _, m in ipairs(MOBS) do if entities[m.id] then if m.tag == "in" then enemiesAlive = enemiesAlive + 1 else critAlive = critAlive + 1 end end end
local R = { miners = types.smartminingdrone or 0, fighters = types.smartcombatdrone or 0, enemiesAlive = enemiesAlive, crittersAlive = critAlive, critterHits = CRITTER_HITS or 0, shots = SHOTS, lastOreBreak = math.floor(LAST_BREAK), logs = #LOGS, firstLog = LOGS[1], spawned = #drones, maxAlive = maxAlive, dupes = dupes }
local hp = { home.pos[1] + 0.5, home.pos[2] + 1.5 }
local inR, inRMined, outMined, protMined = 0, 0, 0, 0
for i, o in ipairs(ores) do
  local d = len(dist({ o[1] + 0.5, o[2] + 0.5 }, hp))
  local mined = tiles[K(o[1], o[2])] == nil
  if protected[K(o[1], o[2])] then if mined then protMined = protMined + 1 end
  elseif d <= radius - 1.5 then inR = inR + 1; if mined then inRMined = inRMined + 1 end
  elseif d > radius + 1.5 and mined then outMined = outMined + 1 end
end
R.oresInRadius, R.minedInRadius, R.minedOutside, R.protectedMined = inR, inRMined, outMined, protMined
local broken = 0; for x = 0, W - 1 do for y = 0, GROUND - 1 do if not tiles[K(x, y)] then broken = broken + 1 end end end
R.brokenTiles = broken
if MODE == "dock" then
  local ore = 0; for k, v in pairs(home.container) do if k ~= "cobblestone" then ore = ore + v end end
  R.oreInStorage = ore
else
  local ore = 0
  for _, e in pairs(entities) do if e.kind == "itemdrop" and e.item.name ~= "cobblestone" and len(dist(e.pos, home.pos)) < 3 then ore = ore + e.item.count end end
  R.oreNearPlayer = ore
  local inv = 0; for k, v in pairs(INVENTORY) do if k ~= "cobblestone" then inv = inv + v end end
  R.oreInInventory = inv
end
-- перевірка «речі до гравця»: скільки вантажу в дронах у момент зламу/зняття
local rescuePlayer
local dropsBefore = {}
if RESCUE then
  for id, e in pairs(entities) do if e.kind == "itemdrop" then dropsBefore[id] = true end end
  local carried = 0
  for _, d in ipairs(drones) do if entities[d.id] then
    for _, it in ipairs(d.env.self.cargo or {}) do carried = carried + (it.count or 1) end
  end end
  R.cargoAtBreak = carried
  if RESCUE.player then rescuePlayer = newEntity({ kind = "player", pos = { RESCUE.player[1], RESCUE.player[2] } }) end
  if RESCUE.killOne then
    -- дрон із вантажем збили (die без dismiss)
    for _, d in ipairs(drones) do if entities[d.id] and (d.env.self.cargoCount or 0) > 0 then
      R.killedCargo = d.env.self.cargoCount
      call(d, "die"); entities[d.id] = nil
      break
    end end
  end
end
-- зняття / злам дому
if MODE == "dock" then call(home, "die") else call(home, "uninit") end
entities[home.id] = nil
for tick = 1, 60 * 6 do
  TICK = TICK + 1
  local keep = {}
  for _, m in ipairs(PENDING) do
    if TICK >= m.pr._at then local e = entities[m.id]; local h = e and e.handlers and e.handlers[m.name]
      if h then local prev = current; current = e; m.pr._res = h(m.name, false, table.unpack(m.args)); m.pr._ok = true; current = prev end
      m.pr._done = true else keep[#keep + 1] = m end
  end
  PENDING = keep
  for _, d in ipairs(drones) do if entities[d.id] then call(d, "update", dt); if d.env.shouldDie() then call(d, "die"); entities[d.id] = nil end end end
end
local left = 0; for _, d in ipairs(drones) do if entities[d.id] then left = left + 1 end end
R.aliveAfterHomeGone = left
if RESCUE then
  local atPlayer, elsewhere = 0, 0
  for id, e in pairs(entities) do if e.kind == "itemdrop" and not dropsBefore[id] then
    if rescuePlayer and len(dist(e.pos, rescuePlayer.pos)) < 0.5 then atPlayer = atPlayer + (e.item.count or 1)
    else elsewhere = elsewhere + (e.item.count or 1) end
  end end
  R.dropsAtPlayer = atPlayer; R.dropsElsewhere = elsewhere
end
if IDLE_TRACE then
  local parts = {}
  for k2, v in pairs(IDLE_TRACE) do parts[#parts + 1] = k2 .. "=" .. v end
  table.sort(parts); R.idle = table.concat(parts, " ")
end
return R
