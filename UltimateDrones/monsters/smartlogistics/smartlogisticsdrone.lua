require "/scripts/smartdrone/spritescale.lua"
require "/scripts/smartdrone/park.lua"
-- Smart Drones: логістичний дрон станції.
-- Бере в станції завдання (стак + скриня), відносить, кладе; залишок повертає в станцію.
-- Стани: idle -> requesting -> carry -> (returning) -> idle
require "/scripts/smartdrone/rescue.lua"

local DEFAULTS = {
  flySpeed = 20,
  flyForce = 150,
  keepLoaded = true,
  keepLoadedRadius = 16,
  keepLoadedInterval = 0.25,
  keepLoadedLookahead = 1.5,
  jobInterval = 0.5,
  depositRange = 2.0,
  carryTimeout = 60
}

local M = {}
local function log(fmt, ...)
  if sb and sb.logInfo then sb.logInfo("[SmartDrones] " .. fmt, ...) end
end
local function vlen(v) return math.sqrt(v[1] * v[1] + v[2] * v[2]) end

function init()
  SmartSpriteScale.apply("smartlogisticsdrone")
  local user = config.getParameter("droneConfig", {}) or {}
  self.cfg = {}
  for k, v in pairs(DEFAULTS) do
    if user[k] ~= nil then self.cfg[k] = user[k] else self.cfg[k] = v end
  end
  self.homeId = config.getParameter("homeId")
  self.kind = config.getParameter("droneKind", 1)
  self.dockPos = config.getParameter("dockPos") or mcontroller.position()
  self.state = "idle"
  self.job = nil
  self.carried = nil
  self.jobTimer = 0
  self.carryTime = 0
  self.pingTimer = 0
  self.misses = 0
  self.keepTimer = 0
  self.idleTime = 0
  self.dead = false
  local id = entity.id() or 0
  self.angle = (id % 8) / 8 * math.pi * 2

  if message and message.setHandler then
    message.setHandler("smartDrone_dismiss", function(_, _, playerId) smartDrone_dismiss(playerId) end)
  end
  pcall(monster.setDamageTeam, { type = "ghostly", team = 0 })
  pcall(monster.setAggressive, false)
  pcall(monster.setDamageOnTouch, false)
  log("logistics drone %s init: home=%s", entity.id(), self.homeId)
end

function M.loadAround(p, r)
  if not world.loadRegion or not p then return end
  pcall(world.loadRegion, { p[1] - r, p[2] - r, p[1] + r, p[2] + r })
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
  if s.job and s.job.pos then M.loadAround(s.job.pos, 4) end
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
    log("logistics drone %s: home %s not answering, self-destruct", entity.id(), s.homeId)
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
  local a = s.angle + s.idleTime * 0.5
  M.flyTo(s, { s.dockPos[1] + math.cos(a) * 2, s.dockPos[2] + 4 + math.sin(a) * 0.8 })
end

function update(dt)
  if self.dead then return end
  local s = self
  M.checkHome(s, dt)
  if s.dead then return end
  M.keepLoaded(s, dt)
  s.jobTimer = s.jobTimer - dt
  local parkIdle = (s.state == "idle" or s.state == "requesting") and not s.carried
  if SmartDronePark.tick(s, dt, parkIdle) then SmartDronePark.vanish(s) return end

  if s.state == "idle" then
    M.hover(s, dt)
    if s.jobTimer <= 0 and s.homeId and world.entityExists(s.homeId) then
      s.jobTimer = s.cfg.jobInterval
      s.jobPromise = world.sendEntityMessage(s.homeId, "smartDrone_requestJob", entity.id())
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
      if type(job) == "table" and job.item and job.chest then
        s.job = job
        s.carried = job.item
        s.carryTime = 0
        s.state = "carry"
      else
        s.state = "idle"
      end
    end

  elseif s.state == "carry" then
    s.carryTime = s.carryTime + dt
    local j = s.job
    local target = { j.pos[1] + 0.5, j.pos[2] + 1 }
    local d = M.flyTo(s, target)
    if not world.entityExists(j.chest) or s.carryTime > s.cfg.carryTimeout then
      s.state = "returning"
    elseif d <= s.cfg.depositRange then
      local ok, rest = pcall(world.containerAddItems, j.chest, s.carried)
      if ok and (not rest or (rest.count or 0) <= 0) then
        s.carried = nil
        s.job = nil
        s.state = "idle"
        s.jobTimer = 0
      else
        if ok and rest then s.carried = rest end
        s.state = "returning"
      end
    end

  elseif s.state == "returning" then
    local d = M.flyTo(s, { s.dockPos[1], s.dockPos[2] + 1.5 })
    if d <= 2.0 then
      if s.carried and s.homeId and world.entityExists(s.homeId) then
        world.sendEntityMessage(s.homeId, "smartDrone_returnItem", entity.id(), s.carried)
      elseif s.carried then
        world.spawnItem(s.carried, mcontroller.position())
      end
      s.carried = nil
      s.job = nil
      s.state = "idle"
    end
  end
end

function smartDrone_dismiss(playerId)
  if self.dead then return end
  if self.carried then SmartDroneRescue.drop({ self.carried }, playerId) end
  self.carried = nil
  self.dead = true
  pcall(status.setResource, "health", 0)
end

function shouldDie()
  return self.dead
end

function die()
  if self.carried then SmartDroneRescue.drop({ self.carried }); self.carried = nil end
end
