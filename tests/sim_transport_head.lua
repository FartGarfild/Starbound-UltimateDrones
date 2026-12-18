-- Імітація логістики: станція зі сховищем, скрині з маркерами, логістичні дрони
local ROOT, SCENARIO, SECONDS = ...
local entities, nextId = {}, 1
local function newEntity(e) e.id = nextId; nextId = nextId + 1; entities[e.id] = e; return e end
local function dist(a, b) return { a[1] - b[1], a[2] - b[2] } end
local function len(v) return math.sqrt(v[1]^2 + v[2]^2) end
TICK, PENDING, LOGS = 0, {}, {}
SIM_T = 0
PLAYER_POS = { 700, 100 }
LOADED_R = 80
local SECT = {}
local function sk(x, y) return math.floor(x / 32) .. "," .. math.floor(y / 32) end
function isLoaded(p)
  if math.sqrt((p[1] - PLAYER_POS[1])^2 + (p[2] - PLAYER_POS[2])^2) <= LOADED_R then return true end
  local s = SECT[sk(p[1], p[2])]
  return s ~= nil and SIM_T >= s.readyAt and SIM_T <= s.expires
end
local function loadRegion(r)
  local all = true
  for x = math.floor(r[1] / 32) * 32, r[3], 32 do
    for y = math.floor(r[2] / 32) * 32, r[4], 32 do
      local k = sk(x, y); local s = SECT[k]
      local inst = math.sqrt((x + 16 - PLAYER_POS[1])^2 + (y + 16 - PLAYER_POS[2])^2) <= LOADED_R
      if not s or SIM_T > s.expires then SECT[k] = { readyAt = inst and SIM_T or SIM_T + 0.3, expires = SIM_T + 2 }; if not inst then all = false end
      else s.expires = SIM_T + 2; if SIM_T < s.readyAt then all = false end end
    end
  end
  return all
end
local PROPS = {}
UNLOADED_DRONES = 0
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
  loadRegion = function(r) return loadRegion(r) end,
  getProperty = function(k) return PROPS[k] end,
  setProperty = function(k, v) PROPS[k] = v end,
  itemDropQuery = function() return {} end, monsterQuery = function() return {} end, playerQuery = function() return {} end,
  objectQuery = function(p, r, opt)
    local out = {}
    for id, e in pairs(entities) do
      if e.kind == "object" and isLoaded(e.pos) and len(dist(e.pos, p)) <= r and (not opt or not opt.name or opt.name == e.name) then out[#out + 1] = id end
    end
    return out
  end,
  containerSize = function(id) local e = entities[id]; if not (e and e.cont and isLoaded(e.pos)) then return nil end return e.cont.size end,
  containerTakeAt = function(id, slot) local e = entities[id]; local s = e and e.cont and isLoaded(e.pos) and e.cont.slots[slot]
    if not s then return nil end e.cont.slots[slot] = nil; return { name = s.name, count = s.count } end,
  containerItemAt = function(id, slot) local e = entities[id]; local s = e and e.cont and e.cont.slots[slot]; return s and { name = s.name, count = s.count } or nil end,
  containerItems = function(id) local e = entities[id]; local out = {}
    if e and e.cont then for i = 0, e.cont.size - 1 do local s = e.cont.slots[i]; if s then out[#out + 1] = { name = s.name, count = s.count } end end end
    return out end,
  containerTakeNumItemsAt = function(id, slot, n) local e = entities[id]; local s = e and e.cont and e.cont.slots[slot]
    if not s then return nil end
    local take = math.min(n, s.count); s.count = s.count - take; if s.count <= 0 then e.cont.slots[slot] = nil end
    return { name = s.name, count = take } end,
  containerItemsCanFit = function(id, item) local e = entities[id]; if not (e and e.cont) then return 0 end return canFit(e.cont, item) end,
  containerAddItems = function(id, item) local e = entities[id]; if not (e and e.cont and isLoaded(e.pos)) then return item end return addItems(e.cont, item) end,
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
local SCRIPTS = { smartcargodrone = "/monsters/smartcargo/smartcargodrone.lua", smartminingdrone = "/monsters/smartdrone/smartminingdrone.lua",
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

