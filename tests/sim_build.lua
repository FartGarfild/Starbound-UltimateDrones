-- Імітація будівництва: гравець з рюкзаком-будівельником, сітка тайлів (передній/задній план),
-- правило опори Starbound (тайл ставиться лише поруч з іншим тайлом), інвентар гравця.
local ROOT, SCENARIO, SECONDS, TIER = ...
TIER = TIER or "smartbuilderpack2"
local entities, nextId = {}, 1
local function newEntity(e) e.id = nextId; nextId = nextId + 1; entities[e.id] = e; return e end
local function dist(a, b) return { a[1] - b[1], a[2] - b[2] } end
local function len(v) return math.sqrt(v[1]^2 + v[2]^2) end
TICK, PENDING, LOGS = 0, {}, {}
local current

-- ---- світ тайлів ----
local GRID = { foreground = {}, background = {} }
local function k(x, y) return x .. "," .. y end
local function getT(layer, x, y) return GRID[layer][k(x, y)] end
local GROUND = 99
for x = 0, 400 do for y = 60, GROUND do GRID.foreground[k(x, y)] = "dirt"; GRID.background[k(x, y)] = "dirt" end end
PLACED, PLACE_FAILS, WRONG_LAYER = 0, 0, 0
local MATERIALS = { cobblestone = 7, fubrick = 300, elderbricks = 301, glass = 9 }
local ITEMS = {
  cobblestonematerial = { materialId = 7, shortdescription = "Бруківка" },
  fubrick = { materialId = 300, shortdescription = "Цегла" },
  elderbrickmaterial = { materialId = 301, shortdescription = "Стародавня цегла" },
  glassmaterial = { materialId = 9, shortdescription = "Скло" },
  ironbar = { shortdescription = "Залізний злиток" }
}
local player
local function playerBlocks(x, y)   -- гравець 2x3 тайли з центром у pos
  local p = player.pos
  return x >= math.floor(p[1] - 1) and x <= math.floor(p[1] + 0.5) and y >= math.floor(p[2] - 1.5) and y <= math.floor(p[2] + 1.4)
end
local function supported(x, y, layer)
  local other = layer == "foreground" and "background" or "foreground"
  if getT(other, x, y) then return true end
  for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
    if getT("foreground", x + d[1], y + d[2]) or getT("background", x + d[1], y + d[2]) then return true end
  end
  return false
end

world = {
  xwrap = function(x) return x end,
  distance = dist,
  magnitude = function(a, b) return len(dist(a, b)) end,
  entityExists = function(id) return id ~= nil and entities[id] ~= nil end,
  entityPosition = function(id) local e = entities[id]; return e and { e.pos[1], e.pos[2] } or nil end,
  material = function(p, layer)
    local m = getT(layer, math.floor(p[1]), math.floor(p[2]))
    return m or false
  end,
  placeMaterial = function(p, layer, mat, hue, overlap)
    local x, y = math.floor(p[1]), math.floor(p[2])
    if layer ~= "foreground" and layer ~= "background" then WRONG_LAYER = WRONG_LAYER + 1 return false end
    if not MATERIALS[mat] then PLACE_FAILS = PLACE_FAILS + 1 return false end
    if getT(layer, x, y) or not supported(x, y, layer) or (layer == "foreground" and playerBlocks(x, y)) then
      PLACE_FAILS = PLACE_FAILS + 1
      return false
    end
    GRID[layer][k(x, y)] = mat
    PLACED = PLACED + 1
    return true
  end,
  loadRegion = function() return true end,
  playerQuery = function() return {} end,
  spawnItem = function(item, pos) newEntity({ kind = "itemdrop", pos = { pos[1], pos[2] }, item = { name = item.name, count = item.count } }) end,
  spawnMonster = function(mtype, pos, params) SPAWN(mtype, pos, params); return nil end,
  sendEntityMessage = function(id, name, ...)
    local pr = { _done = false, _ok = false, _at = TICK + 2 }
    function pr:finished() return self._done end
    function pr:succeeded() return self._ok end
    function pr:result() return self._res end
    PENDING[#PENDING + 1] = { pr = pr, id = id, name = name, args = { ... } }
    return pr
  end,
}
sb = { logInfo = function(f, ...) LOGS[#LOGS + 1] = string.format(f, ...) end, logError = function(f, ...) LOGS[#LOGS + 1] = "ERR " .. string.format(f, ...) end }
root = { assetJson = function(p) return ASSET_JSON(p) end,
  itemConfig = function(n) local c = ITEMS[n]; if not c then error("no item " .. tostring(n)) end return { config = c } end,
  materialConfig = function(n) local id = MATERIALS[n]; if not id then return nil end return { config = { materialId = id } } end }

local function loadInto(path, env)
  local f = assert(io.open(ROOT .. path)); local src = f:read("a"); f:close()
  assert(load(src, "@" .. path, "t", env))()
end
local function makeEnv(e, params)
  local env = setmetatable({}, { __index = _G })
  env.self = {}
  env.storage = {}
  env.require = function(path) env.__req = env.__req or {}
    if not env.__req[path] then env.__req[path] = true; loadInto(path, env) end end
  env.config = { getParameter = function(kk, def) local v = params[kk]; if v == nil then return def end return v end }
  env.effect = { config = function() return params end, addStatModifierGroup = function() return 1 end, removeStatModifierGroup = function() end }
  env.entity = { id = function() return e.id end, position = function() return { e.pos[1], e.pos[2] } end }
  env.mcontroller = { position = function() return { e.pos[1], e.pos[2] } end,
    controlApproachVelocity = function(v, f) e.ctrl = v; e.force = f end,
    velocity = function() return e.vel and { e.vel[1], e.vel[2] } or { 0, 0 } end,
    controlFace = function(d) e.face = d end }
  env.animator = { setAnimationState = function(tp, s) e.anim = s end }
  env.monster = { setDamageTeam = function() end, setAggressive = function() end, setDamageOnTouch = function() end }
  env.status = { resource = function() return PLAYER_HP or 100 end, setResource = function() end, setPersistentEffects = function() end, clearPersistentEffects = function() end }
  env.message = { setHandler = function(n, f) e.handlers = e.handlers or {}; e.handlers[n] = f end }
  return env
end
local function call(e, env, fname, ...)
  local prev = current; current = e
  local r = env[fname](...)
  current = prev
  return r
end
local drones = {}
function SPAWN(mtype, pos, params)
  assert(mtype == "smartbuilderdrone", "unexpected " .. mtype)
  local d = newEntity({ kind = "monster", mtype = mtype, pos = { pos[1], pos[2] }, vel = { 0, 0 } })
  d.env = makeEnv(d, params)
  loadInto("/monsters/smartbuilder/smartbuilderdrone.lua", d.env)
  call(d, d.env, "init")
  drones[#drones + 1] = d
end

-- ---- гравець: інвентар + властивості + скрипт playergive + статус-ефект рюкзака ----
player = newEntity({ kind = "player", pos = { 150, GROUND + 2.5 } })
INV = {}
PROPS = {}
local penv = makeEnv(player, {})
TAKES = 0
penv.player = {
  getProperty = function(n) return PROPS[n] end,
  setProperty = function(n, v) PROPS[n] = v end,
  equippedItem = function(slot) if slot == "back" then return { name = TIER, parameters = {} } end end,
  giveItem = function(it) INV[it.name] = (INV[it.name] or 0) + (it.count or 1) end,
  hasCountOfItem = function(it) return INV[it.name] or 0 end,
  consumeItem = function(it) TAKES = TAKES + 1; local n = INV[it.name] or 0
    if n >= (it.count or 1) then INV[it.name] = n - (it.count or 1); return it end return nil end,
}
loadInto("/scripts/smartdrone/playergive.lua", penv)
call(player, penv, "init")
local packEnv = makeEnv(player, { tierKey = TIER })
loadInto("/stats/effects/smartbuilderpack/smartbuilderpack.lua", packEnv)
call(player, packEnv, "init")

local function stepAll(dt)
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
  if TICK % 10 == 0 and not PACK_OFF then call(player, packEnv, "update", 10 / 60) end
  for _, d in ipairs(drones) do if entities[d.id] then
    call(d, d.env, "update", dt)
    local v = d.ctrl or { 0, 0 }; local mx = (d.force or 0) * dt
    for i = 1, 2 do local dv = v[i] - d.vel[i]; dv = math.max(-mx, math.min(mx, dv)); d.vel[i] = d.vel[i] + dv end
    d.pos[1] = d.pos[1] + d.vel[1] * dt; d.pos[2] = d.pos[2] + d.vel[2] * dt
    if d.env.shouldDie() then call(d, d.env, "die"); entities[d.id] = nil end
  end end
end
local function run(sec) for _ = 1, math.floor(sec * 60) do stepAll(1 / 60) end end
local function status()
  local h = player.handlers.smartDrone_buildStatus
  return h and h() or nil
end
local function count(layer, x0, y0, x1, y1, mat)
  local n = 0
  for x = x0, x1 do for y = y0, y1 do if getT(layer, x, y) == mat then n = n + 1 end end end
  return n
end
local R = {}

-- кімната 12x8 на землі: x 140..151, y 100..107; гравець стоїть усередині
local A, B = { 140, 100 }, { 151, 107 }
local function job(t) t.a = t.a or A; t.b = t.b or B; return t end

if SCENARIO == "room" then
  INV.cobblestonematerial = 200; INV.fubrick = 200
  -- старий блок у стіні: має лишитися (нічого не ламаємо)
  GRID.foreground[k(151, 104)] = "glass"
  PROPS.smartdrones_build = job({ shape = "room", layers = "both", fgItem = "cobblestonematerial", bgItem = "fubrick", door = true, active = true, id = 1 })
  run(SECONDS)
  local s = status()
  R.done = s.done; R.placed = s.placed; R.skipped = s.skipped; R.failed = s.failed; R.total = s.total
  R.fgBorder = count("foreground", 140, 100, 151, 107, "cobblestone")
  R.fgInside = count("foreground", 141, 101, 150, 106, "cobblestone")
  R.door = count("foreground", 140, 101, 140, 103, "cobblestone")
  R.bg = count("background", 140, 100, 151, 107, "fubrick")
  R.glassKept = (getT("foreground", 151, 104) == "glass")
  R.invCobble = INV.cobblestonematerial; R.invBrick = INV.fubrick
elseif SCENARIO == "walkaway" then
  INV.cobblestonematerial = 200
  PROPS.smartdrones_build = job({ shape = "room", layers = "fg", fgItem = "cobblestonematerial", door = false, active = true, id = 1 })
  run(SECONDS / 2)
  R.failedWhileStanding = status().failed
  player.pos = { 120, GROUND + 2.5 }   -- гравець вийшов з кімнати
  run(SECONDS / 2)
  local s = status()
  R.fg = count("foreground", 140, 100, 151, 107, "cobblestone"); R.done = s.done; R.failed = s.failed
elseif SCENARIO == "far" then
  -- завдання далеко: дрони не летять, статус каже «задалеко»; підійшов — будують
  INV.cobblestonematerial = 100
  PROPS.smartdrones_build = job({ a = { 300, 100 }, b = { 309, 100 }, shape = "fill", layers = "fg", fgItem = "cobblestonematerial", active = true, id = 1 })
  run(15)
  local s = status()
  R.far1 = s.far; R.placed1 = count("foreground", 300, 100, 309, 100, "cobblestone")
  player.pos = { 290, GROUND + 2.5 }
  run(30)
  s = status()
  R.far2 = s.far; R.placed2 = count("foreground", 300, 100, 309, 100, "cobblestone"); R.done = s.done
elseif SCENARIO == "big" then
  INV.cobblestonematerial = 2000; INV.fubrick = 2000
  PROPS.smartdrones_build = { a = { 120, 100 }, b = { 159, 109 }, shape = "room", layers = "both", fgItem = "cobblestonematerial", bgItem = "fubrick", door = false, active = true, id = 1 }
  player.pos = { 140, 112 }
  run(SECONDS)
  local s = status()
  R.done = s.done; R.placed = s.placed; R.total = s.total
elseif SCENARIO == "tequila" then
  -- гравець стоїть: через 1 хв таргани сідають на землю й п'ють; пішов — летять за ним
  PROPS.smartdrones_settings = { pack = { idleMinutes = 1 } }
  INV.cobblestonematerial = 100
  -- спершу є робота: поки будують, не сідають
  PROPS.smartdrones_build = job({ a = { 130, 100 }, b = { 135, 100 }, shape = "fill", layers = "fg", fgItem = "cobblestonematerial", active = true, id = 1 })
  local function snap()
    local out = {}
    for _, d in ipairs(drones) do if entities[d.id] then
      out[#out + 1] = { anim = d.anim, x = d.pos[1], y = d.pos[2], vx = d.vel[1], vy = d.vel[2], face = d.face }
    end end
    return out
  end
  run(20)
  R.builtFirst = count("foreground", 130, 100, 135, 100, "cobblestone")
  run(45)
  local s1 = snap()
  local seated, onGround, still, facing = 0, 0, 0, 0
  for _, d in ipairs(s1) do
    if d.anim == "tequila" then seated = seated + 1 end
    if math.abs(d.y - (GROUND + 1 + 0.95)) < 0.4 then onGround = onGround + 1 end
    if math.abs(d.vx) + math.abs(d.vy) < 0.3 then still = still + 1 end
    if (player.pos[1] - d.x) * (d.face or 0) > 0 then facing = facing + 1 end
  end
  local xs = {}
  for _, d in ipairs(s1) do xs[#xs + 1] = string.format("%.1f", d.x) end
  local minGap, minPlayer = 99, 99
  for i = 1, #s1 do
    minPlayer = math.min(minPlayer, math.abs(s1[i].x - player.pos[1]))
    for j = i + 1, #s1 do minGap = math.min(minGap, math.abs(s1[i].x - s1[j].x)) end
  end
  R.minGap = minGap; R.minPlayer = minPlayer
  R.n = #s1; R.seated = seated; R.onGround = onGround; R.still = still; R.facing = facing; R.seatsX = table.concat(xs, " ")
  player.pos = { 170, GROUND + 2.5 }
  run(5)
  local s2 = snap()
  local flying, near = 0, 0
  for _, d in ipairs(s2) do
    if d.anim == "idle" then flying = flying + 1 end
    if math.abs(d.x - 170) < 6 then near = near + 1 end
  end
  R.flyingAfterMove = flying; R.nearAfterMove = near
  -- нове завдання під час «текіли»: гравець стоїть, але є робота — встають і будують
  run(65)
  R.seatedAgain = 0
  for _, d in ipairs(snap()) do if d.anim == "tequila" then R.seatedAgain = R.seatedAgain + 1 end end
  PROPS.smartdrones_build = job({ a = { 165, 100 }, b = { 175, 100 }, shape = "fill", layers = "fg", fgItem = "cobblestonematerial", active = true, id = 2 })
  run(25)
  R.builtSecond = count("foreground", 165, 100, 175, 100, "cobblestone")
elseif SCENARIO == "layers" then
  -- спершу лише передній (стіни), потім окремо задній план
  INV.cobblestonematerial = 200; INV.fubrick = 200
  PROPS.smartdrones_build = job({ shape = "room", layers = "fg", fgItem = "cobblestonematerial", bgItem = "fubrick", door = false, active = true, id = 1 })
  run(SECONDS / 2)
  R.fgAfter1 = count("foreground", 140, 100, 151, 107, "cobblestone")
  R.bgAfter1 = count("background", 140, 100, 151, 107, "fubrick")
  R.done1 = status().done
  local j = PROPS.smartdrones_build; j.layers = "bg"; j.id = 2
  run(SECONDS / 2)
  R.fgAfter2 = count("foreground", 140, 100, 151, 107, "cobblestone")
  R.bgAfter2 = count("background", 140, 100, 151, 107, "fubrick")
  R.done2 = status().done
  R.invCobble = INV.cobblestonematerial; R.invBrick = INV.fubrick
elseif SCENARIO == "shortage" then
  -- блоків бракує: будують скільки є, потім чекають; докинули — добудовують
  INV.cobblestonematerial = 10
  PROPS.smartdrones_build = job({ a = { 130, 100 }, b = { 159, 100 }, shape = "fill", layers = "fg", fgItem = "cobblestonematerial", active = true, id = 1 })
  run(SECONDS / 2)
  local s = status()
  R.placed1 = count("foreground", 130, 100, 159, 100, "cobblestone"); R.missing1 = table.concat(s.missing, ","); R.done1 = s.done
  INV.cobblestonematerial = (INV.cobblestonematerial or 0) + 50
  run(SECONDS / 2)
  s = status()
  R.placed2 = count("foreground", 130, 100, 159, 100, "cobblestone"); R.done2 = s.done; R.inv = INV.cobblestonematerial
elseif SCENARIO == "floating" then
  -- рамка в повітрі, торкається землі лише однією ногою-стовпом: будується від опори
  INV.elderbrickmaterial = 300
  PROPS.smartdrones_build = job({ a = { 160, 100 }, b = { 160, 112 }, shape = "fill", layers = "fg", fgItem = "elderbrickmaterial", active = true, id = 1 })
  run(SECONDS / 3)
  local j2 = { a = { 160, 113 }, b = { 175, 120 }, shape = "frame", layers = "fg", fgItem = "elderbrickmaterial", active = true, id = 7 }
  PROPS.smartdrones_build = j2
  run(SECONDS * 2 / 3)
  local s = status()
  R.pillar = count("foreground", 160, 100, 160, 112, "elderbricks")
  R.frame = count("foreground", 160, 113, 175, 120, "elderbricks"); R.frameWant = 2 * 16 + 2 * 6
  R.done = s.done; R.failed = s.failed
  -- окрема фігура зовсім без опори: не ставиться, рахується як невдала
  PROPS.smartdrones_build = { a = { 200, 130 }, b = { 203, 131 }, shape = "fill", layers = "fg", fgItem = "elderbrickmaterial", active = true, id = 9 }
  run(40)
  s = status()
  R.airPlaced = count("foreground", 200, 130, 203, 131, "elderbricks"); R.airFailed = s.failed; R.airTotal = s.total
elseif SCENARIO == "notblock" then
  INV.ironbar = 50
  PROPS.smartdrones_build = job({ shape = "fill", layers = "fg", fgItem = "ironbar", active = true, id = 1 })
  run(10)
  local s = status()
  R.failed = s.failed; R.notblock = s.notblock; R.total = s.total; R.inv = INV.ironbar
elseif SCENARIO == "stop" then
  INV.cobblestonematerial = 500
  PROPS.smartdrones_build = job({ a = { 120, 100 }, b = { 179, 110 }, shape = "fill", layers = "fg", fgItem = "cobblestonematerial", active = true, id = 1 })
  run(8)
  PROPS.smartdrones_build.active = false
  local before = count("foreground", 120, 100, 179, 110, "cobblestone")
  run(20)
  R.placedAtStop = before
  R.placedAfter = count("foreground", 120, 100, 179, 110, "cobblestone")
  R.statusActive = status().active
end

-- закон збереження блоків: інвентар + поставлене + у дронах + на землі = початкове
local carried, ground = {}, {}
for _, e in pairs(entities) do
  if e.kind == "monster" and e.env.self.carried then for n, c in pairs(e.env.self.carried) do carried[n] = (carried[n] or 0) + c end end
  if e.kind == "itemdrop" then ground[e.item.name] = (ground[e.item.name] or 0) + e.item.count end
end
local function fmt(t) local kk = {}; for n, c in pairs(t) do kk[#kk + 1] = n .. "=" .. c end; table.sort(kk); return table.concat(kk, " ") end
R.carried = fmt(carried); R.ground = fmt(ground); R.inventory = fmt(INV)
R.TAKES = TAKES; R.PLACED = PLACED; R.PLACE_FAILS = PLACE_FAILS; R.WRONG_LAYER = WRONG_LAYER
local alive = 0; for _, d in ipairs(drones) do if entities[d.id] then alive = alive + 1 end end
R.drones = alive
-- зняли рюкзак: дрони зникають, блоки повертаються
call(player, packEnv, "uninit"); PACK_OFF = true
run(6)
local carried2, ground2 = 0, 0
for _, e in pairs(entities) do
  if e.kind == "monster" then carried2 = carried2 + 1 end
  if e.kind == "itemdrop" then ground2 = ground2 + e.item.count end
end
R.dronesAfterUnequip = carried2; R.groundAfterUnequip = ground2; R.inventoryAfterUnequip = fmt(INV)
return R
