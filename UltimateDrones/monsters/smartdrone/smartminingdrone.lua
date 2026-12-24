require "/scripts/smartdrone/spritescale.lua"
require "/scripts/smartdrone/park.lua"
-- Smart Mining Drones: логіка дрона
-- Ціль видає "дім" (док або рюкзак) повідомленням smartDrone_requestTarget.
-- Стани: idle -> requesting -> mine -> collect -> (idle | return)
require "/scripts/smartdrone/rescue.lua"

local DEFAULTS = {
  workRadius = 30,
  flySpeed = 14,
  flyForce = 80,
  mineRange = 2.5,
  drillTime = 2.0,
  miningPower = 20,
  mineInterval = 0.2,
  damageType = "beamish",
  harvestLevel = 99,
  targetTimeout = 20,
  collectTime = 0.6,
  collectMinTime = 0.15,
  pickupRadius = 3.5,
  cargoCapacity = 200,
  dropOverflowAtDock = true,
  pauseNearEnemies = false,
  keepLoaded = true,        -- док: тримати ділянку навколо себе й цілі завантаженою
  keepLoadedRadius = 16,
  keepLoadedInterval = 0.25,
  keepLoadedLookahead = 1.5,  -- с: підвантажувати й точку, де дрон буде за цей час
  enemyCheckRadius = 20
}

local M = {}

local function log(fmt, ...)
  if sb and sb.logInfo then sb.logInfo("[SmartDrones] " .. fmt, ...) end
end

local function vlen(v) return math.sqrt(v[1] * v[1] + v[2] * v[2]) end
local function center(p) return { p[1] + 0.5, p[2] + 0.5 } end

function init()
  SmartSpriteScale.apply("smartminingdrone")
  local user = config.getParameter("droneConfig", {}) or {}
  self.cfg = {}
  for k, v in pairs(DEFAULTS) do
    if user[k] ~= nil then self.cfg[k] = user[k] else self.cfg[k] = v end
  end

  self.homeId = config.getParameter("homeId")
  self.kind = config.getParameter("droneKind", 1)
  self.mode = config.getParameter("homeMode", "dock")
  self.dockPos = config.getParameter("dockPos") or mcontroller.position()
  self.homeLast = self.dockPos

  self.state = "idle"
  self.target = nil
  self.targetTimer = 0
  self.mineTimer = 0
  self.collectTimer = 0
  self.collectPos = nil
  self.cargo = {}
  self.cargoCount = 0
  self.reqPromise = nil
  self.nextTarget = nil
  self.givePromise = nil
  self.giveBroken = false
  self.collectAge = 0
  self.reqCooldown = 0
  self.lastEmpty = false
  self.pingPromise = nil
  self.pingTimer = 0
  self.misses = 0
  self.enemyTimer = 0
  self.paused = false
  self.dead = false
  self.idleTime = 0
  self.keepTimer = 0

  local id = entity.id() or 0
  self.hoverOffset = { ((id % 7) - 3) * 1.3, 3 + (id % 3) * 0.8 }

  if message and message.setHandler then
    message.setHandler("smartDrone_dismiss", function(_, _, playerId)
      log("drone %s: dismissed by home", entity.id())
      smartDrone_dismiss(playerId)
    end)
  end
  log("drone %s init: home=%s mode=%s", entity.id(), self.homeId, self.mode)
  pcall(monster.setDamageTeam, { type = "ghostly", team = 0 })
  pcall(monster.setAggressive, false)
  pcall(monster.setDamageOnTouch, false)
end

-- ---------- дім ----------

function M.homePos(s)
  if s.mode == "owner" then
    local ok, p = pcall(world.entityPosition, s.homeId)
    if ok and p then s.homeLast = p end
    return s.homeLast
  end
  return s.dockPos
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
    log("drone %s: home %s not answering, self-destruct", entity.id(), s.homeId)
    smartDrone_dismiss()
    return
  end
  if s.homeId and world.entityExists(s.homeId) then
    s.pingPromise = world.sendEntityMessage(s.homeId, "smartDrone_ping", entity.id(), s.kind)
  end
end

function M.release(s, tile, bad)
  if tile and s.homeId and world.entityExists(s.homeId) then
    world.sendEntityMessage(s.homeId, "smartDrone_release", entity.id(), tile, bad and true or false)
  end
end

function M.enemiesNear(s, dt)
  if not s.cfg.pauseNearEnemies then return false end
  s.enemyTimer = s.enemyTimer - dt
  if s.enemyTimer > 0 then return s.paused end
  s.enemyTimer = 0.5
  s.paused = false
  local ok, ids = pcall(world.monsterQuery, M.homePos(s), s.cfg.enemyCheckRadius)
  if ok and ids then
    for _, id in ipairs(ids) do
      if id ~= entity.id() then
        local ok2, aggr = pcall(world.entityAggressive, id)
        if ok2 and aggr then s.paused = true break end
      end
    end
  end
  return s.paused
end

-- ---------- утримання ділянки завантаженою (лише для дока) ----------

function M.loadAround(p, r)
  if not world.loadRegion or not p then return true end
  local ok, res = pcall(world.loadRegion, { p[1] - r, p[2] - r, p[1] + r, p[2] + r })
  return (not ok) or res ~= false
end

function M.keepLoaded(s, dt)
  if s.mode ~= "dock" or not s.cfg.keepLoaded then return end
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
  if s.target then M.loadAround(center(s.target), 4) end
  if s.nextTarget then M.loadAround(center(s.nextTarget), 4) end
end

-- ---------- рух ----------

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

function M.hover(s, home, dt)
  s.idleTime = s.idleTime + dt
  local bob = math.sin(s.idleTime * 2) * 0.4
  M.flyTo(s, { home[1] + s.hoverOffset[1], home[2] + s.hoverOffset[2] + bob })
end

-- ---------- вантаж ----------

function M.addCargo(s, item)
  local count = item.count or 1
  for _, c in ipairs(s.cargo) do
    if c.name == item.name and item.parameters == nil and c.parameters == nil then
      c.count = c.count + count
      s.cargoCount = s.cargoCount + count
      return
    end
  end
  table.insert(s.cargo, { name = item.name, count = count, parameters = item.parameters })
  s.cargoCount = s.cargoCount + count
end

function M.pickupAround(s, pos)
  local ok, drops = pcall(world.itemDropQuery, pos, s.cfg.pickupRadius)
  if not ok or not drops then return end
  for _, id in ipairs(drops) do
    if s.cargoCount >= s.cfg.cargoCapacity then return end
    local item = world.takeItemDrop(id, entity.id())
    if item then M.addCargo(s, item) end
  end
end

function M.deposit(s)
  local home = M.homePos(s)
  if s.mode == "owner" then
    for _, item in ipairs(s.cargo) do world.spawnItem(item, home) end
    s.cargo = {}
    s.cargoCount = 0
    return
  end
  local left = {}
  for _, item in ipairs(s.cargo) do
    local rest = item
    if s.homeId and world.entityExists(s.homeId) then
      rest = world.containerAddItems(s.homeId, item)
    end
    if rest and (rest.count or 0) > 0 then
      if s.cfg.dropOverflowAtDock then world.spawnItem(rest, home) else table.insert(left, rest) end
    end
  end
  s.cargo = {}
  s.cargoCount = 0
  for _, r in ipairs(left) do M.addCargo(s, r) end
end

-- рюкзак: віддати вантаж прямо в інвентар власника (скрипт playergive.lua)
function M.useDirectGive(s)
  return s.mode == "owner" and not s.giveBroken
end

function M.deliverToOwner(s)
  if s.givePromise or s.cargoCount <= 0 then return end
  if not (s.homeId and world.entityExists(s.homeId)) then return end
  s.giveItems = s.cargo
  s.cargo = {}
  s.cargoCount = 0
  s.givePromise = world.sendEntityMessage(s.homeId, "smartDrone_give", s.giveItems)
end

function M.pollGive(s)
  local pr = s.givePromise
  if not pr or not pr:finished() then return end
  local ok = pr:succeeded() and pr:result() == true
  s.givePromise = nil
  if not ok then
    -- обробника немає: повертаємось до старої схеми (принести й скинути поряд)
    s.giveBroken = true
    log("drone %s: direct give unavailable, falling back to dropping items near player", entity.id())
    for _, it in ipairs(s.giveItems or {}) do M.addCargo(s, it) end
  end
  s.giveItems = nil
end

function M.dropCargo(s)
  -- руда не пропадає: переноситься до гравця (rescue.lua)
  SmartDroneRescue.drop(s.cargo, s.rescueTo, s.homeId)
  s.cargo = {}
  s.cargoCount = 0
end

-- ---------- запит цілі ----------

function M.sendRequest(s, pos)
  if s.reqPromise or not (s.homeId and world.entityExists(s.homeId)) then return end
  s.reqPromise = world.sendEntityMessage(s.homeId, "smartDrone_requestTarget", entity.id(), pos)
end

-- повертає: "target" (ціль у s.nextTarget), "empty", або nil (ще чекаємо)
function M.pollRequest(s)
  local pr = s.reqPromise
  if not pr then return nil end
  if not pr:finished() then return nil end
  local res = pr:succeeded() and pr:result() or nil
  s.reqPromise = nil
  if type(res) == "table" and res[1] and res[2] then
    s.nextTarget = { res[1], res[2] }
    return "target"
  end
  return "empty"
end

function M.startMine(s, t)
  -- таймаут = час на роботу + розрахунковий час польоту (для далеких цілей дока)
  local d = vlen(world.distance(center(t), mcontroller.position()))
  s.targetLimit = s.cfg.targetTimeout + d / math.max(1, s.cfg.flySpeed) * 1.5
  s.target = t
  s.nextTarget = nil
  s.state = "mine"
  s.targetTimer = 0
  s.mineTimer = 0
  s.drillTimer = 0
  s.lastEmpty = false
end

function M.dropsLeft(s, pos)
  local ok, drops = pcall(world.itemDropQuery, pos, s.cfg.pickupRadius)
  return ok and drops and #drops > 0
end

-- ---------- головний цикл ----------

function update(dt)
  if self.dead then return end
  local s = self
  M.checkHome(s, dt)
  if s.dead then return end

  M.keepLoaded(s, dt)
  local pos = mcontroller.position()
  local home = M.homePos(s)
  local paused = M.enemiesNear(s, dt)
  s.reqCooldown = s.reqCooldown - dt
  -- станція: без руди дрон ховається в док
  local parkIdle = (s.state == "idle" or s.state == "requesting") and s.cargoCount == 0 and s.lastEmpty
    and not s.nextTarget and not s.target and vlen(world.distance(pos, home)) < 6
  if SmartDronePark.tick(s, dt, parkIdle) then SmartDronePark.vanish(s) return end

  if paused and s.state == "mine" then
    M.release(s, s.target, false)
    s.target = nil
    s.state = "idle"
  end
  if paused and s.nextTarget then
    M.release(s, s.nextTarget, false)
    s.nextTarget = nil
  end

  M.pollGive(s)
  if M.useDirectGive(s) and s.cargoCount > 0 then M.deliverToOwner(s) end

  if s.state == "idle" then
    if not M.useDirectGive(s) and (s.cargoCount >= s.cfg.cargoCapacity or (s.lastEmpty and s.cargoCount > 0)) then
      s.state = "return"
    elseif s.nextTarget and not paused then
      M.startMine(s, s.nextTarget)
    elseif s.reqPromise then
      s.state = "requesting"
      M.hover(s, home, dt)
    elseif not paused and s.reqCooldown <= 0 and s.homeId and world.entityExists(s.homeId) then
      M.sendRequest(s, pos)
      s.state = "requesting"
      M.hover(s, home, dt)
    else
      M.hover(s, home, dt)
    end

  elseif s.state == "requesting" then
    M.hover(s, home, dt)
    if not s.reqPromise then
      s.state = "idle"
    else
      local r = M.pollRequest(s)
      if r == "target" then
        M.startMine(s, s.nextTarget)
      elseif r == "empty" then
        s.lastEmpty = true
        s.reqCooldown = 1.5
        s.state = "idle"
      end
    end

  elseif s.state == "mine" then
    local t = s.target
    s.targetTimer = s.targetTimer + dt
    local mat = world.material(t, "foreground")
    if mat == nil then
      -- ділянка цілі ще не завантажена: летимо й чекаємо
      if (s.targetTimer > (s.targetLimit or s.cfg.targetTimeout)) then
        M.release(s, t, false)
        s.target = nil
        s.state = "idle"
      else
        M.loadAround(center(t), 4)
        M.flyTo(s, center(t))
      end
    elseif mat == false then
      M.release(s, t, false)
      s.state = "collect"
      s.collectTimer = s.cfg.collectTime
      s.collectAge = 0
      s.collectPos = center(t)
      s.target = nil
      s.nextTarget = nil
      if not paused and s.cargoCount < s.cfg.cargoCapacity then M.sendRequest(s, s.collectPos) end
    elseif s.mode == "owner" and vlen(world.distance(center(t), home)) > s.cfg.workRadius + 10 then
      M.release(s, t, false)
      s.target = nil
      s.state = "idle"
    elseif (s.targetTimer > (s.targetLimit or s.cfg.targetTimeout)) then
      M.release(s, t, true)
      s.target = nil
      s.state = "idle"
    else
      local d = M.flyTo(s, center(t))
      if d <= s.cfg.mineRange then
        -- буріння: спершу drillTime секунд біля тайла, потім удари
        s.drillTimer = (s.drillTimer or 0) + dt
        if s.drillTimer >= s.cfg.drillTime then
          s.mineTimer = s.mineTimer - dt
          if s.mineTimer <= 0 then
            s.mineTimer = s.cfg.mineInterval
            world.damageTiles({ t }, "foreground", pos, s.cfg.damageType, s.cfg.miningPower, s.cfg.harvestLevel)
          end
        end
      end
    end

  elseif s.state == "collect" then
    M.flyTo(s, s.collectPos)
    M.pickupAround(s, s.collectPos)
    local r = M.pollRequest(s)
    if r == "empty" then s.lastEmpty = true; s.reqCooldown = 1.5 end
    s.collectTimer = s.collectTimer - dt
    s.collectAge = s.collectAge + dt
    local done = s.collectTimer <= 0
      or (s.collectAge >= s.cfg.collectMinTime and not M.dropsLeft(s, s.collectPos))
    if s.cargoCount >= s.cfg.cargoCapacity and not M.useDirectGive(s) then
      if s.nextTarget then M.release(s, s.nextTarget, false); s.nextTarget = nil end
      s.state = "return"
    elseif done then
      if s.nextTarget and not paused then
        M.startMine(s, s.nextTarget)
      else
        s.state = "idle"
      end
    end

  elseif s.state == "return" then
    local d = M.flyTo(s, { home[1], home[2] + 1.5 })
    if d <= 2.0 then
      M.deposit(s)
      s.lastEmpty = false
      s.state = "idle"
    end
  end
end

-- ---------- службові колбеки ----------

function smartDrone_dismiss(playerId)
  if self.dead then return end
  self.rescueTo = playerId
  if self.target then M.release(self, self.target, false) end
  if self.nextTarget then M.release(self, self.nextTarget, false) end
  M.dropCargo(self)
  self.dead = true
  pcall(status.setResource, "health", 0)
end

function shouldDie()
  return self.dead
end

function die()
  if self.cargoCount and self.cargoCount > 0 then M.dropCargo(self) end
end
