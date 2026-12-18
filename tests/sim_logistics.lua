-- Імітація логістики: станція зі сховищем, скрині з маркерами, логістичні дрони
local ROOT, SCENARIO, SECONDS = ...
local entities, nextId = {}, 1
local function newEntity(e) e.id = nextId; nextId = nextId + 1; entities[e.id] = e; return e end
local function dist(a, b) return { a[1] - b[1], a[2] - b[2] } end
local function len(v) return math.sqrt(v[1]^2 + v[2]^2) end
TICK, PENDING, LOGS = 0, {}, {}
local current
local CAT = { fish = "food", seed = "farm", ironore = "ore", copperore = "ore", leather = "drop", monsterdrop = "drop", money = "currency", weirdthing = "weird", gem = "gem" }
local MAXSTACK = { gem = 20 }
local function maxStack(n) return MAXSTACK[n] or 1000 end

-- контейнер: { size, slots = {[0..size-1] = {name,count}} }
local function container(name, pos, size, contents)
  local e = newEntity({ kind = "object", name = name, pos = pos, cont = { size = size, slots = {} } })
  for i, it in ipairs(contents or {}) do e.cont.slots[i - 1] = { name = it[1], count = it[2] } end
  return e
end
local function canFit(c, item)
  local room = 0
  for i = 0, c.size - 1 do
    local s = c.slots[i]
    if not s then room = room + maxStack(item.name)
    elseif s.name == item.name then room = room + (maxStack(item.name) - s.count) end
  end
  return math.min(room, item.count or 1)
end
local function addItems(c, item)
  local left = item.count or 1
  for i = 0, c.size - 1 do
    local s = c.slots[i]
    if s and s.name == item.name and left > 0 then
      local put = math.min(left, maxStack(item.name) - s.count); s.count = s.count + put; left = left - put
    end
  end
  for i = 0, c.size - 1 do
    if not c.slots[i] and left > 0 then
      local put = math.min(left, maxStack(item.name)); c.slots[i] = { name = item.name, count = put }; left = left - put
    end
  end
  if left > 0 then return { name = item.name, count = left } end
  return nil
end

world = {
  xwrap = function(x) return x end,
  distance = dist,
  magnitude = function(a, b) return len(dist(a, b)) end,
  entityExists = function(id) return id ~= nil and entities[id] ~= nil end,
  entityPosition = function(id) local e = entities[id]; return e and { e.pos[1], e.pos[2] } or nil end,
  entityName = function(id) local e = entities[id]; return e and e.name end,
  objectSpaces = function(id) local e = entities[id]; if not e then return {} end return e.spaces or { { 0, 0 } } end,
  monsterType = function(id) local e = entities[id]; return e and e.mtype end,
  material = function() return false end, mod = function() return nil end,
  isTileProtected = function() return false end, damageTiles = function() end,
  loadRegion = function() return true end,
  itemDropQuery = function() return {} end, monsterQuery = function() return {} end, playerQuery = function() return {} end,
  objectQuery = function(p, r, opt)
    local out = {}
    for id, e in pairs(entities) do
      if e.kind == "object" and len(dist(e.pos, p)) <= r and (not opt or not opt.name or opt.name == e.name) then out[#out + 1] = id end
    end
    return out
  end,
  containerSize = function(id) local e = entities[id]; return e and e.cont and e.cont.size or nil end,
  containerItemAt = function(id, slot) local e = entities[id]; local s = e and e.cont and e.cont.slots[slot]; return s and { name = s.name, count = s.count } or nil end,
  containerItems = function(id) local e = entities[id]; local out = {}
    if e and e.cont then for i = 0, e.cont.size - 1 do local s = e.cont.slots[i]; if s then out[#out + 1] = { name = s.name, count = s.count } end end end
    return out end,
  containerTakeNumItemsAt = function(id, slot, n) local e = entities[id]; local s = e and e.cont and e.cont.slots[slot]
    if not s then return nil end
    local take = math.min(n, s.count); s.count = s.count - take; if s.count <= 0 then e.cont.slots[slot] = nil end
    return { name = s.name, count = take } end,
  containerItemsCanFit = function(id, item) local e = entities[id]; if not (e and e.cont) then return 0 end return canFit(e.cont, item) end,
  containerAddItems = function(id, item) local e = entities[id]; if not (e and e.cont) then return item end return addItems(e.cont, item) end,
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
  itemConfig = function(n) return { config = { category = CAT[n] } } end,
  modConfig = function() error("no") end }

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
  env.config = { getParameter = function(k, def) local v = params[k]; if v == nil then return def end return v end }
  env.entity = { id = function() return e.id end, position = function() return { e.pos[1], e.pos[2] } end }
  env.mcontroller = { position = function() return { e.pos[1], e.pos[2] } end,
    controlApproachVelocity = function(v, f) e.ctrl = v; e.force = f end,
    velocity = function() return e.vel and { e.vel[1], e.vel[2] } or { 0, 0 } end }
  env.monster = { setDamageTeam = function() end, setAggressive = function() end, setDamageOnTouch = function() end }
  env.status = { setResource = function() end }
  env.message = { setHandler = function(n, f) e.handlers = e.handlers or {}; e.handlers[n] = f end }
  return env
end
local function call(e, fname, ...)
  local prev = current; current = e
  local r = e.env[fname](...)
  current = prev
  return r
end
local SCRIPTS = { smartminingdrone = "/monsters/smartdrone/smartminingdrone.lua",
  smartcombatdrone = "/monsters/smartcombat/smartcombatdrone.lua",
  smartlogisticsdrone = "/monsters/smartlogistics/smartlogisticsdrone.lua" }
local drones = {}
function SPAWN(mtype, pos, params)
  local d = newEntity({ kind = "monster", mtype = mtype, pos = { pos[1], pos[2] }, vel = { 0, 0 } })
  d.env = makeEnv(d, params)
  loadInto(SCRIPTS[mtype], d.env)
  call(d, "init")
  drones[#drones + 1] = d
end

-- ---- сцена ----
local dock = container("smartdronedock", { 100, 100 }, 16, {
  { "ironore", 30 }, { "copperore", 20 }, { "monsterdrop", 5 }, { "money", 50 }, { "weirdthing", 3 }, { "gem", 12 }, { "fish", 4 }, { "seed", 6 } })
dock.env = makeEnv(dock, { tierKey = "smartdronedock", objectName = "smartdronedock" })
loadInto("/objects/smartdrone/smartdronedock.lua", dock.env)
local A = container("woodenchest", { 110, 100 }, 4, { { "ironore", 10 } })      -- такий самий предмет
local B = container("woodenchest", { 85, 100 }, 4, { { "leather", 2 } })        -- та сама категорія ("drop")
local C = container("woodenchest", { 120, 100 }, 4, { { "copperore", 1 } })     -- НЕ позначена
local D = container("woodenchest", { 95, 110 }, 2, { { "money", 1000 }, { "money", 1000 } }) -- позначена, але повна
local H = container("woodenchest", { 105, 115 }, 1, { { "gem", 15 } })          -- влізе лише 5 з 12
local furnace = container("smartdronedock2", { 130, 100 }, 48, {})              -- інша станція (не можна)
-- корабельна шафка 4x4, прив'язка зміщена: тайли x 138..141, y 99..102
local LOCKER = container("shadowshiplocker", { 140, 100 }, 64, { { "weirdthing", 1 } })
LOCKER.spaces = {}
for dx = -2, 1 do for dy = -1, 2 do LOCKER.spaces[#LOCKER.spaces + 1] = { dx, dy } end end
local marker = function(x, y) return newEntity({ kind = "object", name = "smartlogisticsmarker", pos = { x, y } }) end
marker(143.5, 103)
-- один маркер «Куди» на кілька скринь
local E1 = container("woodenchest", { 58, 100 }, 4, { { "fish", 1 } })
local E2 = container("woodenchest", { 62, 100 }, 4, { { "seed", 1 } })
local E3 = container("woodenchest", { 66, 100 }, 4, { { "fish", 1 } })   -- 5 тайлів від маркера: не прив'язана
marker(60, 101)
-- дві порожні скрині під одним маркером
local F1 = container("woodenchest", { 48, 100 }, 4, {})
local F2 = container("woodenchest", { 50, 100 }, 4, {})
marker(49, 101.5)   -- впритул до краю шафки: 4.6 від прив'язки, ~2.1 до найближчого тайла
marker(111.5, 100); marker(86, 101); marker(96, 111); marker(106, 115); marker(131, 100)
marker(70, 100)                                                                   -- маркер без скрині
local dockPlayerBreak = (SCENARIO == "removeChest")
call(dock, "init")
if SCENARIO == "fill" then
  local r = dock.handlers.smartDrone_setHubOptions("x", false, { fillEmpty = true })
  FILL_REPLY = r and r.fillEmpty
end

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
  if entities[dock.id] and TICK % 10 == 0 then call(dock, "update", 10 / 60) end
  for _, d in ipairs(drones) do if entities[d.id] then
    call(d, "update", dt)
    local v = d.ctrl or { 0, 0 }; local mx = (d.force or 0) * dt
    for i = 1, 2 do local dv = v[i] - d.vel[i]; dv = math.max(-mx, math.min(mx, dv)); d.vel[i] = d.vel[i] + dv end
    d.pos[1] = d.pos[1] + d.vel[1] * dt; d.pos[2] = d.pos[2] + d.vel[2] * dt
    if d.env.shouldDie() then call(d, "die"); entities[d.id] = nil end
  end end
end

local removedAt
for t = 1, SECONDS * 60 do
  stepAll(1 / 60)
  -- сценарій: прибрати скриню A, щойно хтось несе туди вантаж
  if SCENARIO == "removeChest" and not removedAt then
    for _, d in ipairs(drones) do
      if entities[d.id] and d.mtype == "smartlogisticsdrone" and d.env.self.job and d.env.self.job.chest == A.id then
        A.removedContents = entities[A.id].cont; entities[A.id] = nil; removedAt = t / 60
        for i = 0, A.cont.size - 1 do local s = A.cont.slots[i]; if s then world.spawnItem(s, A.pos) end end
        break
      end
    end
  end
end

local function contents(e)
  local out = {}
  if not e.cont then return out end
  for i = 0, e.cont.size - 1 do local s = e.cont.slots[i]; if s then out[s.name] = (out[s.name] or 0) + s.count end end
  return out
end
local function fmt(t) local k = {}; for n, c in pairs(t) do k[#k + 1] = n .. "=" .. c end; table.sort(k); return table.concat(k, " ") end
local R = {}
R.dock = fmt(contents(dock)); R.A = fmt(contents(A)); R.B = fmt(contents(B)); R.C = fmt(contents(C))
R.D = fmt(contents(D)); R.H = fmt(contents(H)); R.otherDock = fmt(contents(furnace))
R.LOCKER = fmt(contents(LOCKER))
R.F1 = fmt(contents(F1)); R.F2 = fmt(contents(F2)); R.fillReply = tostring(FILL_REPLY); R.storageFill = tostring(dock.env.storage.fillEmpty)
R.E1 = fmt(contents(E1)); R.E2 = fmt(contents(E2)); R.E3 = fmt(contents(E3))
local nLog, nMine = 0, 0
for _, d in ipairs(drones) do if entities[d.id] then if d.mtype == "smartlogisticsdrone" then nLog = nLog + 1 else nMine = nMine + 1 end end end
R.logisticsDrones, R.miningDrones = nLog, nMine
-- закон збереження: усе, що було, має бути десь (скрині + станція + дрони + земля)
local total = {}
local function addT(t) for n, c in pairs(t) do total[n] = (total[n] or 0) + c end end
for _, e in pairs(entities) do
  if e.cont then addT(contents(e)) end
  if e.kind == "itemdrop" then addT({ [e.item.name] = e.item.count }) end
  if e.kind == "monster" and e.env.self.carried then addT({ [e.env.self.carried.name] = e.env.self.carried.count }) end
end
R.total = fmt(total)
R.removedAt = removedAt or -1
-- злам станції: несені предмети мають впасти на землю
call(dock, "die"); entities[dock.id] = nil
for _ = 1, 60 * 5 do stepAll(1 / 60) end
local left = 0; for _, d in ipairs(drones) do if entities[d.id] then left = left + 1 end end
R.aliveAfterDockGone = left
return R
