-- Smart Drones: дрон-будівельник рюкзака.
-- Бере в рюкзака тайл (смартфон гравця тримає завдання), бере блоки з інвентаря гравця,
-- летить і ставить. Нічого не ламає: зайнятий тайл просто пропускається.
-- Стани: idle -> requesting -> (fetch) -> place -> idle; returning (віддати залишок блоків)

local DEFAULTS = {
  flySpeed = 20,
  flyForce = 160,
  keepLoaded = true,
  keepLoadedRadius = 12,
  keepLoadedInterval = 0.5,
  jobInterval = 0.4,
  placeInterval = 0.3,
  placeRange = 2.5,
  blockBatch = 1000,
  giveRange = 3.0,
  taskTimeout = 30,
  idleReturn = 4
}

local M = {}
local function log(fmt, ...)
  if sb and sb.logInfo then sb.logInfo("[SmartDrones] " .. fmt, ...) end
end
local function vlen(v) return math.sqrt(v[1] * v[1] + v[2] * v[2]) end

function init()
  local user = config.getParameter("droneConfig", {}) or {}
  self.cfg = {}
  for k, v in pairs(DEFAULTS) do
    if user[k] ~= nil then self.cfg[k] = user[k] else self.cfg[k] = v end
  end
  self.homeId = config.getParameter("homeId")
  self.kind = config.getParameter("droneKind", 1)
  self.state = "idle"
  self.tile = nil
  self.carried = nil          -- { [назва блока] = кількість } — може нести кілька видів одразу
  self.jobTimer = 0
  self.placeTimer = 0
  self.taskTime = 0
  self.idleTime = 0
  self.noWork = 0
  self.pingTimer = 0
  self.misses = 0
  self.keepTimer = 0
  self.dead = false
  local id = entity.id() or 0
  self.angle = (id % 8) / 8 * math.pi * 2

  if message and message.setHandler then
    message.setHandler("smartDrone_dismiss", function() smartDrone_dismiss() end)
  end
  pcall(monster.setDamageTeam, { type = "ghostly", team = 0 })
  pcall(monster.setAggressive, false)
  pcall(monster.setDamageOnTouch, false)
  log("builder drone %s init: home=%s", entity.id(), self.homeId)
end

function M.homePos(s)
  local p = s.homeId and world.entityPosition(s.homeId)
  return p or mcontroller.position()
end

function M.keepLoaded(s, dt)
  if not (s.cfg.keepLoaded and world.loadRegion) then return end
  s.keepTimer = s.keepTimer - dt
  if s.keepTimer > 0 then return end
  s.keepTimer = s.cfg.keepLoadedInterval
  local r = s.cfg.keepLoadedRadius
  local p = mcontroller.position()
  pcall(world.loadRegion, { p[1] - r, p[2] - r, p[1] + r, p[2] + r })
  if s.tile then
    local q = { s.tile.x, s.tile.y }
    pcall(world.loadRegion, { q[1] - 3, q[2] - 3, q[1] + 3, q[2] + 3 })
  end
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
    log("builder drone %s: home %s not answering, self-destruct", entity.id(), s.homeId)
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
  local hp = M.homePos(s)
  local a = s.angle + s.idleTime * 0.6
  M.flyTo(s, { hp[1] + math.cos(a) * 2.5, hp[2] + 3 + math.sin(a) * 0.8 })
end

function M.report(s, result)
  if s.tile and s.homeId and world.entityExists(s.homeId) then
    world.sendEntityMessage(s.homeId, "smartDrone_buildReport", entity.id(),
      { x = s.tile.x, y = s.tile.y, layer = s.tile.layer }, result)
  end
  s.tile = nil
end

function M.carriedNames(s)
  local out = {}
  for name, n in pairs(s.carried or {}) do
    if n > 0 then out[#out + 1] = name end
  end
  return out
end

-- віддати залишок блоків гравцю
function M.giveBack(s)
  local items = {}
  for name, n in pairs(s.carried or {}) do
    if n > 0 then items[#items + 1] = { name = name, count = n } end
  end
  if #items > 0 then
    if s.homeId and world.entityExists(s.homeId) then
      world.sendEntityMessage(s.homeId, "smartDrone_give", items)
    else
      for _, it in ipairs(items) do world.spawnItem(it, mcontroller.position()) end
    end
  end
  s.carried = nil
end

local function occupied(pos, layer)
  local m = world.material(pos, layer)
  return m ~= nil and m ~= false
end

function update(dt)
  if self.dead then return end
  local s = self
  M.checkHome(s, dt)
  if s.dead then return end
  M.keepLoaded(s, dt)
  s.jobTimer = s.jobTimer - dt
  s.placeTimer = s.placeTimer - dt

  if s.state == "idle" then
    M.hover(s, dt)
    if s.carried and s.noWork >= s.cfg.idleReturn then
      s.state = "returning"
    elseif s.jobTimer <= 0 and s.homeId and world.entityExists(s.homeId) then
      s.jobTimer = s.cfg.jobInterval
      s.reqPromise = world.sendEntityMessage(s.homeId, "smartDrone_buildRequest", entity.id(),
        mcontroller.position(), M.carriedNames(s))
      s.state = "requesting"
    end

  elseif s.state == "requesting" then
    M.hover(s, dt)
    local pr = s.reqPromise
    if not pr then
      s.state = "idle"
    elseif pr:finished() then
      local t = pr:succeeded() and pr:result() or nil
      s.reqPromise = nil
      if type(t) == "table" and t.x and t.material then
        s.tile = t
        s.noWork = 0
        s.taskTime = 0
        if s.carried and (s.carried[t.item] or 0) > 0 then
          s.state = "place"
        else
          s.state = "fetch"
        end
      else
        s.noWork = s.noWork + 1
        s.state = "idle"
      end
    end

  elseif s.state == "fetch" then
    -- до гравця: здати інший блок, узяти потрібний
    s.taskTime = s.taskTime + dt
    local d = M.flyTo(s, M.homePos(s))
    if s.taskTime > s.cfg.taskTimeout then
      M.report(s, "fail")
      s.state = "idle"
    elseif not s.takePromise and d <= s.cfg.giveRange then
      s.takePromise = world.sendEntityMessage(s.homeId, "smartDrone_takeBlocks", s.tile.item,
        math.min(s.cfg.blockBatch, s.tile.take or s.cfg.blockBatch))
    elseif s.takePromise and s.takePromise:finished() then
      local n = s.takePromise:succeeded() and tonumber(s.takePromise:result()) or 0
      s.takePromise = nil
      if n and n > 0 then
        s.carried = s.carried or {}
        s.carried[s.tile.item] = (s.carried[s.tile.item] or 0) + n
        s.state = "place"
      else
        M.report(s, "noBlocks")
        s.state = "idle"
      end
    end

  elseif s.state == "place" then
    s.taskTime = s.taskTime + dt
    local t = s.tile
    local center = { t.x + 0.5, t.y + 0.5 }
    local d = M.flyTo(s, { center[1], center[2] + 1.2 })
    if s.taskTime > s.cfg.taskTimeout then
      M.report(s, "fail")
      s.state = "idle"
    elseif d <= s.cfg.placeRange and s.placeTimer <= 0 then
      s.placeTimer = s.cfg.placeInterval
      if not (s.carried and (s.carried[t.item] or 0) > 0) then
        s.state = "fetch"
        s.taskTime = 0
        return
      elseif occupied(center, t.layer) then
        M.report(s, "exists")
      else
        local ok, placed = pcall(world.placeMaterial, { t.x, t.y }, t.layer, t.material, nil, false)
        if ok and placed then
          s.carried[t.item] = (s.carried[t.item] or 0) - 1
          if s.carried[t.item] <= 0 then s.carried[t.item] = nil end
          if next(s.carried) == nil then s.carried = nil end
          M.report(s, "ok")
        else
          M.report(s, "fail")
        end
      end
      s.state = "idle"
      s.jobTimer = 0
    end

  elseif s.state == "returning" then
    local d = M.flyTo(s, M.homePos(s))
    if d <= s.cfg.giveRange then
      M.giveBack(s)
      s.noWork = 0
      s.state = "idle"
    end
  end
end

function smartDrone_dismiss()
  if self.dead then return end
  M.giveBack(self)
  self.dead = true
  pcall(status.setResource, "health", 0)
end

function shouldDie()
  return self.dead
end

function die()
  for name, n in pairs(self.carried or {}) do
    if n > 0 then world.spawnItem({ name = name, count = n }, mcontroller.position()) end
  end
  self.carried = nil
end
