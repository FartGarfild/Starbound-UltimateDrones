require "/scripts/smartdrone/spritescale.lua"
require "/scripts/smartdrone/park.lua"
-- Smart Drones: вантажний дрон логістичної станції (хаба).
-- Летить до точки 'Звідки', забирає вміст скрині/станції біля маркера, везе в сховище хаба.
-- Стани: idle -> requesting -> outbound -> loading -> inbound -> unloading -> idle
require "/scripts/smartdrone/rescue.lua"

local DEFAULTS = {
  flySpeed = 22,
  flyForce = 160,
  cargoStacks = 4,
  markerRadius = 2.5,
  keepLoaded = true,
  keepLoadedRadius = 16,
  keepLoadedInterval = 0.25,
  keepLoadedLookahead = 1.5,
  jobInterval = 1.0,
  arriveRange = 2.5,
  tripTimeout = 240,
  unloadRetry = 2.0
}
local DOCK_LIKE = {   -- куди НЕ повертати і звідки брати можна (станції - так, інші хаби - ні)
  smartlogisticshub = true, smartlogisticshub2 = true, smartlogisticshub3 = true, smartlogisticshub4 = true
}

require "/scripts/smartdrone/objutil.lua"

local M = {}
local function log(fmt, ...)
  if sb and sb.logInfo then sb.logInfo("[SmartDrones] " .. fmt, ...) end
end
local function vlen(v) return math.sqrt(v[1] * v[1] + v[2] * v[2]) end

function init()
  SmartSpriteScale.apply("smartcargodrone")
  local user = config.getParameter("droneConfig", {}) or {}
  self.cfg = {}
  for k, v in pairs(DEFAULTS) do
    if user[k] ~= nil then self.cfg[k] = user[k] else self.cfg[k] = v end
  end
  self.homeId = config.getParameter("homeId")
  self.kind = config.getParameter("droneKind", 1)
  self.dockPos = config.getParameter("dockPos") or mcontroller.position()
  self.state = "idle"
  self.cargo = {}
  self.job = nil
  self.jobTimer = 0
  self.tripTime = 0
  self.pingTimer = 0
  self.misses = 0
  self.keepTimer = 0
  self.idleTime = 0
  self.unloadTimer = 0
  self.dead = false
  local id = entity.id() or 0
  self.angle = (id % 8) / 8 * math.pi * 2
  if message and message.setHandler then
    message.setHandler("smartDrone_dismiss", function(_, _, playerId) smartDrone_dismiss(playerId) end)
  end
  pcall(monster.setDamageTeam, { type = "ghostly", team = 0 })
  pcall(monster.setAggressive, false)
  pcall(monster.setDamageOnTouch, false)
  log("cargo drone %s init: hub=%s", entity.id(), self.homeId)
end

function M.loadAround(p, r)
  if not world.loadRegion or not p then return true end
  local ok, res = pcall(world.loadRegion, { p[1] - r, p[2] - r, p[1] + r, p[2] + r })
  return (not ok) or res ~= false
end

function M.keepLoaded(s, dt)
  if not s.cfg.keepLoaded then return end
  s.keepTimer = s.keepTimer - dt
  if s.keepTimer > 0 then return end
  s.keepTimer = s.cfg.keepLoadedInterval
  local r = s.cfg.keepLoadedRadius
  local pos = mcontroller.position()
  M.loadAround(pos, r)
  local ok, v = pcall(mcontroller.velocity)
  if ok and v then
    local la = s.cfg.keepLoadedLookahead
    M.loadAround({ pos[1] + v[1] * la, pos[2] + v[2] * la }, r)
  end
  if s.job and s.job.pos then M.loadAround(s.job.pos, 6) end
end

function M.checkHome(s, dt)
  if s.pingPromise and s.pingPromise:finished() then
    local ok = s.pingPromise:succeeded() and s.pingPromise:result() == true
    s.pingPromise = nil
    if ok then s.misses = 0 else s.misses = s.misses + 1 end
  end
  s.pingTimer = s.pingTimer - dt
  if s.pingTimer > 0 then return end
  s.pingTimer = 1.0
  if not (s.homeId and world.entityExists(s.homeId)) then
    s.misses = s.misses + 1
  elseif s.pingPromise then
    s.misses = s.misses + 1
    s.pingPromise = nil
  end
  if s.misses >= 3 then
    log("cargo drone %s: hub %s not answering, self-destruct", entity.id(), s.homeId)
    smartDrone_dismiss()
    return
  end
  if s.homeId and world.entityExists(s.homeId) then
    s.pingPromise = world.sendEntityMessage(s.homeId, "smartDrone_ping", entity.id(), s.kind)
  end
end

function M.flyTo(s, p)
  local d = world.distance(p, mcontroller.position())
  local l = vlen(d)
  local v = { 0, 0 }
  if l > 0.05 then
    local sp = math.min(s.cfg.flySpeed, l * 4)
    v = { d[1] / l * sp, d[2] / l * sp }
  end
  mcontroller.controlApproachVelocity(v, s.cfg.flyForce)
  return l
end

function M.hover(s, dt)
  s.idleTime = s.idleTime + dt
  local a = s.angle + s.idleTime * 0.4
  M.flyTo(s, { s.dockPos[1] + math.cos(a) * 3, s.dockPos[2] + 5 + math.sin(a) * 1 })
end

local function cargoCount(s)
  local n = 0
  for _ in ipairs(s.cargo) do n = n + 1 end
  return n
end

local function isContainer(id)
  local ok, size = pcall(world.containerSize, id)
  return ok and type(size) == "number" and size > 0
end

-- знайти маркер 'Звідки' і контейнер біля нього
function M.findSource(s, pos)
  local ok, markers = pcall(world.objectQuery, pos, 1.5, { name = "smartlogisticssource" })
  if not ok or not markers or #markers == 0 then return nil, "gone" end
  local mp = world.entityPosition(markers[1])
  local marker = markers[1]
  local list = SmartDroneObj.allNear(mp, s.cfg.markerRadius, function(id)
    local name = world.entityName(id)
    if id == marker or id == s.homeId or DOCK_LIKE[name] or name == "smartlogisticsmarker" or not isContainer(id) then return false end
    local cp = world.entityPosition(id)
    for _, a in ipairs(s.job.avoid or {}) do        -- скриня також позначена 'Куди' -> не брати
      local dd = world.distance(cp, a)
      if dd[1] * dd[1] + dd[2] * dd[2] < 0.25 then return false end
    end
    return true
  end)
  return list
end

function M.takeFrom(s, cid)
  local ok, size = pcall(world.containerSize, cid)
  if not ok or not size then return 0 end
  local took = 0
  for slot = 0, size - 1 do
    if cargoCount(s) >= s.cfg.cargoStacks then break end
    local it = world.containerItemAt(cid, slot)
    if it and it.name then
      local got = world.containerTakeAt(cid, slot)
      if got and got.name then
        table.insert(s.cargo, got)
        took = took + (got.count or 1)
      end
    end
  end
  return took
end

function M.unload(s)
  local keep = {}
  for _, it in ipairs(s.cargo) do
    local ok, rest = pcall(world.containerAddItems, s.homeId, it)
    if not ok then rest = it end
    if rest and (rest.count or 0) > 0 then table.insert(keep, rest) end
  end
  s.cargo = keep
  return #keep == 0
end

function update(dt)
  if self.dead then return end
  local s = self
  M.checkHome(s, dt)
  if s.dead then return end
  M.keepLoaded(s, dt)
  s.jobTimer = s.jobTimer - dt
  local parkIdle = (s.state == "idle" or s.state == "requesting") and #s.cargo == 0 and not s.job
  if SmartDronePark.tick(s, dt, parkIdle) then SmartDronePark.vanish(s) return end

  if s.state == "idle" then
    M.hover(s, dt)
    if #s.cargo > 0 then
      s.state = "inbound"
    elseif s.jobTimer <= 0 and s.homeId and world.entityExists(s.homeId) then
      s.jobTimer = s.cfg.jobInterval
      s.jobPromise = world.sendEntityMessage(s.homeId, "smartDrone_requestTransport", entity.id())
      s.state = "requesting"
    end

  elseif s.state == "requesting" then
    M.hover(s, dt)
    local pr = s.jobPromise
    if not pr then
      s.state = "idle"
    elseif pr:finished() then
      local job = pr:succeeded() and pr:result() or nil
      s.jobPromise = nil
      if type(job) == "table" and job.pos then
        s.job = job
        s.tripTime = 0
        s.state = "outbound"
      else
        s.state = "idle"
      end
    end

  elseif s.state == "outbound" then
    s.tripTime = s.tripTime + dt
    local d = M.flyTo(s, { s.job.pos[1] + 0.5, s.job.pos[2] + 2 })
    if s.tripTime > s.cfg.tripTimeout then
      world.sendEntityMessage(s.homeId, "smartDrone_sourceVisited", entity.id(), s.job.pos, 0, false)
      s.job = nil
      s.state = "idle"
    elseif d <= s.cfg.arriveRange then
      s.state = "loading"
    end

  elseif s.state == "loading" then
    M.flyTo(s, { s.job.pos[1] + 0.5, s.job.pos[2] + 2 })
    -- ділянка джерела має бути завантажена, перш ніж щось вирішувати
    if M.loadAround(s.job.pos, 6) then
      local list, why = M.findSource(s, s.job.pos)
      local took = 0
      for _, cid in ipairs(list or {}) do
        if #s.cargo >= s.cfg.cargoStacks then break end
        took = took + M.takeFrom(s, cid)
      end
      world.sendEntityMessage(s.homeId, "smartDrone_sourceVisited", entity.id(), s.job.pos, took, why == "gone")
      s.job = nil
      s.state = (#s.cargo > 0) and "inbound" or "idle"
    else
      s.tripTime = s.tripTime + dt
      if s.tripTime > s.cfg.tripTimeout then s.job = nil; s.state = "idle" end
    end

  elseif s.state == "inbound" then
    local d = M.flyTo(s, { s.dockPos[1], s.dockPos[2] + 1.5 })
    if d <= 2.0 then
      s.state = "unloading"
      s.unloadTimer = 0
    end

  elseif s.state == "unloading" then
    M.flyTo(s, { s.dockPos[1], s.dockPos[2] + 1.5 })
    s.unloadTimer = s.unloadTimer - dt
    if s.unloadTimer <= 0 then
      s.unloadTimer = s.cfg.unloadRetry
      if M.unload(s) then
        s.state = "idle"
        s.jobTimer = 0
      end
      -- якщо сховище хаба повне - чекаємо, поки сортувальники звільнять місце
    end
  end
end

function smartDrone_dismiss(playerId)
  if self.dead then return end
  SmartDroneRescue.drop(self.cargo or {}, playerId)
  self.cargo = {}
  if self.job and self.homeId and world.entityExists(self.homeId) then
    world.sendEntityMessage(self.homeId, "smartDrone_sourceVisited", entity.id(), self.job.pos, 1, false)
  end
  self.dead = true
  pcall(status.setResource, "health", 0)
end

function shouldDie()
  return self.dead
end

function die()
  SmartDroneRescue.drop(self.cargo or {})
  self.cargo = {}
end
