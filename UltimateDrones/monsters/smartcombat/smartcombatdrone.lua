require "/scripts/smartdrone/spritescale.lua"
require "/scripts/smartdrone/park.lua"
-- Smart Mining Drones: бойовий дрон
-- Шукає агресивних монстрів у радіусі дому (док або гравець), займає вільну
-- позицію з чистою лінією вогню і стріляє. Після вбивства збирає дроп.
-- NPC, гравців і неагресивних монстрів не атакує.
require "/scripts/smartdrone/rescue.lua"

local DEFAULTS = {
  workRadius = 30,
  flySpeed = 20,
  flyForce = 150,
  damage = 10,
  fireInterval = 0.4,
  fireRange = 14,
  keepDistance = 6,
  projectileType = "standardbullet",
  projectileSpeed = 60,
  scaleWithThreat = true,
  retargetInterval = 0.3,
  leash = 15,
  overshoot = 2.0,
  safetyMargin = 1.5,
  blockedGiveUp = 2.5,
  ignoreTime = 6,
  firePosInterval = 0.5,
  collectLoot = true,
  lootRadius = 4,
  lootTime = 1.5,
  lootMinTime = 0.3,
  lootMemory = 5,
  cargoCapacity = 200,
  dropOverflowAtDock = true,
  keepLoaded = true,         -- док: тримати ділянку навколо себе завантаженою
  keepLoadedRadius = 16,
  keepLoadedInterval = 0.25,
  keepLoadedLookahead = 1.5
}

local M = {}

local function log(fmt, ...)
  if sb and sb.logInfo then sb.logInfo("[SmartDrones] " .. fmt, ...) end
end
local function vlen(v) return math.sqrt(v[1] * v[1] + v[2] * v[2]) end

function init()
  SmartSpriteScale.apply("smartcombatdrone")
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

  self.t = 0
  self.targetId = nil
  self.targetLastPos = nil
  self.ignore = {}
  self.seen = {}           -- id ворога в радіусі -> { t = коли бачили, pos = остання позиція }
  self.lootClaims = {}     -- очікувані відповіді дому на бронювання дропу
  self.blockedTime = 0
  self.retarget = 0
  self.fireTimer = 0
  self.firePos = nil
  self.firePosTimer = 0
  self.lootQueue = {}
  self.loot = nil
  self.cargo = {}
  self.cargoCount = 0
  self.givePromise = nil
  self.giveBroken = false
  self.returning = false
  self.pingPromise = nil
  self.pingTimer = 0
  self.misses = 0
  self.dead = false
  self.idleTime = 0
  self.keepTimer = 0

  local id = entity.id() or 0
  self.angle = (id % 12) / 12 * math.pi * 2

  self.levelMult = 1
  if self.cfg.scaleWithThreat then
    local okT, lvl = pcall(world.threatLevel)
    if okT and lvl then
      local okF, m = pcall(root.evalFunction, "weaponDamageLevelMultiplier", lvl)
      if okF and type(m) == "number" and m > 0 then self.levelMult = m end
    end
  end

  if message and message.setHandler then
    message.setHandler("smartDrone_dismiss", function(_, _, playerId)
      log("combat drone %s: dismissed by home", entity.id())
      smartDrone_dismiss(playerId)
    end)
  end
  pcall(monster.setDamageTeam, { type = "friendly", team = 0 })
  pcall(monster.setAggressive, false)
  pcall(monster.setDamageOnTouch, false)
  log("combat drone %s init: home=%s mode=%s dmg=%s x%s", entity.id(), self.homeId, self.mode, self.cfg.damage, self.levelMult)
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
    log("combat drone %s: home %s not answering, self-destruct", entity.id(), s.homeId)
    smartDrone_dismiss()
    return
  end
  if s.homeId and world.entityExists(s.homeId) then
    s.pingPromise = world.sendEntityMessage(s.homeId, "smartDrone_ping", entity.id(), s.kind)
  end
end

-- ---------- цілі ----------

function M.isHostile(id)
  if id == entity.id() then return false end
  if not world.entityExists(id) then return false end
  local okA, aggr = pcall(world.entityAggressive, id)
  if not (okA and aggr) then return false end
  if world.entityCanDamage then
    local okD, can = pcall(world.entityCanDamage, entity.id(), id)
    if okD and can == false then return false end
  end
  return true
end

function M.isDead(id)
  if not world.entityExists(id) then return true end
  if world.entityHealth then
    local ok, h = pcall(world.entityHealth, id)
    if ok and type(h) == "table" and h[1] and h[1] <= 0 then return true end
  end
  return false
end

function M.validTarget(s, id, home)
  if not id or not M.isHostile(id) or M.isDead(id) then return false end
  local p = world.entityPosition(id)
  if not p then return false end
  return vlen(world.distance(p, home)) <= s.cfg.workRadius
end

function M.findTarget(s, home)
  local ok, ids = pcall(world.monsterQuery, home, s.cfg.workRadius)
  if not ok or not ids then return nil end
  local pos = mcontroller.position()
  local best, bestD
  for _, id in ipairs(ids) do
    local ig = s.ignore[id]
    local valid = M.validTarget(s, id, home)
    if valid then s.seen[id] = { t = s.t, pos = world.entityPosition(id) } end
    if not (ig and ig > s.t) and valid then
      local d = vlen(world.distance(world.entityPosition(id), pos))
      if not bestD or d < bestD then best, bestD = id, d end
    end
  end
  return best
end

-- ---------- геометрія ----------

function M.isOpen(p)
  if world.pointTileCollision then
    local ok, hit = pcall(world.pointTileCollision, p)
    if ok then return not hit end
  end
  return true
end

function M.hasLineOfSight(a, b)
  if world.lineTileCollision then
    local ok, hit = pcall(world.lineTileCollision, a, b)
    if ok then return not hit end
  end
  return true
end

-- вільна точка в повітрі з чистою лінією на ціль; ближче до дрона й згори - краще
function M.findFirePos(s, tpos)
  local pos = mcontroller.position()
  local radii = { s.cfg.keepDistance, s.cfg.keepDistance * 0.6, 3, 1.8 }
  for _, r in ipairs(radii) do
    local best, bestScore
    for i = 0, 15 do
      local a = s.angle + i * math.pi / 8
      local p = { tpos[1] + math.cos(a) * r, tpos[2] + math.sin(a) * r }
      if M.isOpen(p) and M.hasLineOfSight(p, tpos) then
        local da = math.abs(((a - s.angle) + math.pi) % (2 * math.pi) - math.pi)
        local score = vlen(world.distance(p, pos)) * 0.5 - math.sin(a) * 2 + da * 3
        if not bestScore or score < bestScore then best, bestScore = p, score end
      end
    end
    if best then return best end
  end
  return nil
end

local OWN_TYPES = { smartminingdrone = true, smartcombatdrone = true, smartlogisticsdrone = true, smartcargodrone = true }
function M.isOwnDrone(id)
  if world.monsterType then
    local ok, t = pcall(world.monsterType, id)
    if ok and t and OWN_TYPES[t] then return true end
  end
  return false
end

-- чи немає на лінії вогню неворожих істот (мирні тварини, NPC, гравці)
function M.lineClear(s, pos, tpos, targetId)
  local d = world.distance(tpos, pos)
  local l = vlen(d)
  if l < 0.01 then return true end
  local mid = { pos[1] + d[1] / 2, pos[2] + d[2] / 2 }
  local ids = {}
  local okM, mons = pcall(world.monsterQuery, mid, l / 2 + 2)
  if okM and mons then for _, id in ipairs(mons) do ids[#ids + 1] = id end end
  if world.npcQuery then
    local okN, npcs = pcall(world.npcQuery, mid, l / 2 + 2)
    if okN and npcs then for _, id in ipairs(npcs) do ids[#ids + 1] = id end end
  end
  if world.playerQuery then
    local okP, pls = pcall(world.playerQuery, mid, l / 2 + 2)
    if okP and pls then for _, id in ipairs(pls) do ids[#ids + 1] = id end end
  end
  for _, id in ipairs(ids) do
    if id ~= targetId and id ~= entity.id() and not M.isOwnDrone(id) and not M.isHostile(id) then
      local p = world.entityPosition(id)
      if p then
        local r = world.distance(p, pos)
        local tproj = (r[1] * d[1] + r[2] * d[2]) / (l * l)
        tproj = math.max(0, math.min(1, tproj))
        local closest = { d[1] * tproj - r[1], d[2] * tproj - r[2] }
        if vlen(closest) < s.cfg.safetyMargin then return false end
      end
    end
  end
  return true
end

-- ---------- утримання ділянки завантаженою (лише для дока) ----------

function M.loadAround(p, r)
  if not world.loadRegion or not p then return end
  pcall(world.loadRegion, { p[1] - r, p[2] - r, p[1] + r, p[2] + r })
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
end

-- ---------- рух і стрільба ----------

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

function M.fire(s, pos, tpos)
  local d = world.distance(tpos, pos)
  local l = vlen(d)
  if l < 0.01 then return end
  local dir = { d[1] / l, d[2] / l }
  pcall(world.spawnProjectile, s.cfg.projectileType, pos, entity.id(), dir, false, {
    power = s.cfg.damage * s.levelMult,
    speed = s.cfg.projectileSpeed,
    timeToLive = (l + s.cfg.overshoot) / s.cfg.projectileSpeed
  })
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
  local ok, drops = pcall(world.itemDropQuery, pos, s.cfg.lootRadius)
  if not ok or not drops then return end
  for _, id in ipairs(drops) do
    local item = world.takeItemDrop(id, entity.id())
    if item then M.addCargo(s, item) end
  end
end

function M.dropsLeft(s, pos)
  local ok, drops = pcall(world.itemDropQuery, pos, s.cfg.lootRadius)
  return ok and drops and #drops > 0
end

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
    s.giveBroken = true
    log("combat drone %s: direct give unavailable, falling back to dropping items near player", entity.id())
    for _, it in ipairs(s.giveItems or {}) do M.addCargo(s, it) end
  end
  s.giveItems = nil
end

function M.deposit(s)
  local home = M.homePos(s)
  if s.mode == "owner" then
    for _, item in ipairs(s.cargo) do world.spawnItem(item, home) end
  else
    for _, item in ipairs(s.cargo) do
      local rest = item
      if s.homeId and world.entityExists(s.homeId) then
        local ok, r = pcall(world.containerAddItems, s.homeId, item)
        if ok then rest = r end
      end
      if rest and (rest.count or 0) > 0 then world.spawnItem(rest, home) end
    end
  end
  s.cargo = {}
  s.cargoCount = 0
end

-- ---------- головний цикл ----------

-- усі вороги, яких бачили в радіусі: загиблий -> бронюємо точку дропу в дому
function M.checkKills(s)
  for id, info in pairs(s.seen) do
    if M.isDead(id) then
      if s.cfg.collectLoot and info.pos and s.homeId and world.entityExists(s.homeId) then
        table.insert(s.lootClaims, { pos = info.pos,
          pr = world.sendEntityMessage(s.homeId, "smartDrone_claimLoot", entity.id(), id) })
      end
      s.seen[id] = nil
    elseif s.t - info.t > s.cfg.lootMemory then
      s.seen[id] = nil
    else
      local p = world.entityPosition(id)
      if p then info.pos = p end
    end
  end
  local keep = {}
  for _, c in ipairs(s.lootClaims) do
    if c.pr:finished() then
      if c.pr:succeeded() and c.pr:result() == true then
        table.insert(s.lootQueue, c.pos)
        if #s.lootQueue > 32 then table.remove(s.lootQueue, 1) end
      end
    else
      keep[#keep + 1] = c
    end
  end
  s.lootClaims = keep
end

function update(dt)
  if self.dead then return end
  local s = self
  M.checkHome(s, dt)
  if s.dead then return end

  M.keepLoaded(s, dt)
  local pos = mcontroller.position()
  local home = M.homePos(s)
  s.t = s.t + dt
  s.fireTimer = s.fireTimer - dt
  s.retarget = s.retarget - dt
  s.firePosTimer = s.firePosTimer - dt

  M.pollGive(s)
  if M.useDirectGive(s) and s.cargoCount > 0 then M.deliverToOwner(s) end

  -- ціль загинула або стала недійсною
  M.checkKills(s)
  if s.targetId and not M.validTarget(s, s.targetId, home) then
    s.targetId = nil
    s.firePos = nil
  end
  if s.retarget <= 0 then
    s.retarget = s.cfg.retargetInterval
    local t = M.findTarget(s, home)
    if t and t ~= s.targetId then
      s.targetId = t
      s.blockedTime = 0
      s.firePos = nil
      s.firePosTimer = 0
    end
  end

  if vlen(world.distance(pos, home)) > s.cfg.workRadius + s.cfg.leash then
    s.targetId = nil
  end

  -- станція: ворогів нема - дрон ховається в док
  local parkIdle = not s.targetId and not s.loot and #s.lootQueue == 0 and s.cargoCount == 0
    and vlen(world.distance(pos, home)) < 6
  if SmartDronePark.tick(s, dt, parkIdle) then SmartDronePark.vanish(s) return end

  if s.targetId then
    -- бій; перерваний збір повертаємо на початок черги
    if s.loot then
      table.insert(s.lootQueue, 1, s.loot.pos)
      s.loot = nil
    end
    local tpos = world.entityPosition(s.targetId)
    s.targetLastPos = tpos
    if s.firePosTimer <= 0 or not s.firePos then
      s.firePosTimer = s.cfg.firePosInterval
      s.firePos = M.findFirePos(s, tpos) or { tpos[1], tpos[2] + 2 }
    end
    M.flyTo(s, s.firePos)
    local dist = vlen(world.distance(tpos, pos))
    if s.fireTimer <= 0 and dist <= s.cfg.fireRange and M.isOpen(pos) and M.hasLineOfSight(pos, tpos) then
      if M.lineClear(s, pos, tpos, s.targetId) then
        s.fireTimer = s.cfg.fireInterval
        s.blockedTime = 0
        M.fire(s, pos, tpos)
      else
        s.blockedTime = s.blockedTime + 0.15
        s.angle = s.angle + math.pi / 3
        s.firePos = nil
        s.fireTimer = 0.15
        if s.blockedTime >= s.cfg.blockedGiveUp then
          s.ignore[s.targetId] = s.t + s.cfg.ignoreTime
          s.targetId = nil
          s.blockedTime = 0
          s.retarget = 0
        end
      end
    end

  elseif s.loot or #s.lootQueue > 0 then
    -- збір дропу на місці вбивства
    if not s.loot then
      local p = table.remove(s.lootQueue, 1)
      s.loot = { pos = p, timer = s.cfg.lootTime, age = 0 }
    end
    local L = s.loot
    M.flyTo(s, L.pos)
    if vlen(world.distance(L.pos, pos)) <= s.cfg.lootRadius then
      M.pickupAround(s, L.pos)
      L.age = L.age + dt
      L.timer = L.timer - dt
      if L.timer <= 0 or (L.age >= s.cfg.lootMinTime and not M.dropsLeft(s, L.pos)) then
        s.loot = nil
      end
    end

  elseif s.cargoCount > 0 and not M.useDirectGive(s) then
    -- віднести здобич у док (або до гравця, якщо пряма видача недоступна)
    local d = M.flyTo(s, { home[1], home[2] + 1.5 })
    if d <= 2.0 then M.deposit(s) end

  else
    s.idleTime = s.idleTime + dt
    local a = s.angle + s.idleTime * 0.6
    M.flyTo(s, { home[1] + math.cos(a) * 3, home[2] + 3 + math.sin(a) * 1.2 })
  end
end

-- ---------- службові колбеки ----------

function smartDrone_dismiss(playerId)
  if self.dead then return end
  SmartDroneRescue.drop(self.cargo or {}, playerId, self.homeId)
  self.cargo = {}
  self.cargoCount = 0
  self.dead = true
  pcall(status.setResource, "health", 0)
end

function shouldDie()
  return self.dead
end

function die()
  -- збита здобич не пропадає
  if self.cargo and #self.cargo > 0 then
    SmartDroneRescue.drop(self.cargo, nil, self.homeId)
    self.cargo = {}
  end
end
