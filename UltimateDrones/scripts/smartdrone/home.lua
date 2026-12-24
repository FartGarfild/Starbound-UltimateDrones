-- Smart Mining Drones: спільна логіка "дому" (док або рюкзак)
-- Дім сканує руду, тримає список дронів, видає цілі без дублів, спавнить дронів до ліміту.

SmartDroneHome = {}
SmartDroneHome.__index = SmartDroneHome

local CLAIM_TTL = 30      -- с, скільки живе бронь тайла без звільнення
local DRONE_TTL = 5       -- с без пінгу => дрон вважається втраченим
local PENDING_TTL = 5     -- с, скільки чекаємо "відмітки" від щойно створеного дрона
local BAD_TTL = 120       -- с, скільки ігнорувати тайл, який не вдалося докопати

local function toSet(list)
  local s = {}
  for _, v in ipairs(list or {}) do s[v] = true end
  return s
end
local function tkey(x, y) return x .. "," .. y end
local function log(fmt, ...)
  if sb and sb.logInfo then sb.logInfo("[SmartDrones] " .. fmt, ...) end
end
local function vlen(v) return math.sqrt(v[1] * v[1] + v[2] * v[2]) end

function SmartDroneHome.new(o)
  local h = setmetatable({}, SmartDroneHome)
  h.mode = o.mode                       -- "dock" | "owner"
  h.getPos = o.getPos                   -- function() -> {x,y}
  h.spawnPos = o.spawnPos or o.getPos
  -- kinds: список типів дронів { type =, count =, config = }; перший тип з рудою визначає сканування
  h.kinds = o.kinds or { { type = o.droneType or "smartminingdrone", count = o.maxDrones or 1, config = o.droneConfig or {} } }
  h.cfg = o.scanConfig or h.kinds[1].config or {}
  h.radius = h.cfg.workRadius or 30
  h.maxDrones = 0
  for _, k in ipairs(h.kinds) do h.maxDrones = h.maxDrones + k.count end
  h.respawnTime = o.respawnTime or 5
  h.tilesPerUpdate = o.tilesPerUpdate or 300
  h.scanOre = o.scanOre ~= false
  -- док сканує блоками з підвантаженням (бачить руду там, де гравця немає)
  h.blockScan = (h.mode == "dock") and (h.cfg or {}).keepLoaded ~= false

  h.modWhitelist = toSet(h.cfg.modWhitelist)
  h.modBlacklist = toSet(h.cfg.modBlacklist)
  h.itemBlacklist = toSet(h.cfg.itemBlacklist)
  h.oreCache = {}

  h.t = 0
  h.drones = {}        -- id -> { t = час останнього пінгу, kind = індекс типу }
  h.ignore = o.ignoreIds or {}   -- дрони попереднього дому (після зміни налаштувань)
  h.pending = {}       -- kind -> список часів спавну, ще не "відмічених"
  for i in ipairs(h.kinds) do h.pending[i] = {} end
  h.spawnCooldown = 1.0
  h.claims = {}        -- key -> { id =, t = }
  h.bad = {}           -- key -> час
  h.candidates = {}
  h.candSet = {}
  -- станції: дрони без роботи ховаються (hasWork(тип, конфіг) -> є робота для цього типу?)
  h.hasWork = (h.mode == "dock") and o.hasWork or nil
  h.parkCfg = o.parkConfig or {}
  if h.parkCfg.enabled == false then h.hasWork = nil end
  h.demand = {}
  h.demandTimer = 0
  h:resetScan()
  log("home %s init: mode=%s maxDrones=%s radius=%s", entity.id(), h.mode, h.maxDrones, h.radius)

  message.setHandler("smartDrone_ping", function(_, _, id, kind) return h:onPing(id, kind) end)
  h.lootClaims = {}
  message.setHandler("smartDrone_claimLoot", function(_, _, id, mobId) return h:onClaimLoot(id, mobId) end)
  message.setHandler("smartDrone_park", function(_, _, id) return h:onPark(id) end)
  if h.scanOre then
    message.setHandler("smartDrone_requestTarget", function(_, _, id, pos) return h:onRequest(id, pos) end)
    message.setHandler("smartDrone_release", function(_, _, id, tile, bad) h:onRelease(id, tile, bad) end)
  end
  return h
end

-- ---------- руда ----------

-- фільтр станції: добувати лише руду, що дає ці предмети (список назв; порожній = усе)
function SmartDroneHome:setOreFilter(list)
  local f = nil
  for _, name in ipairs(list or {}) do
    if type(name) == "string" and name ~= "" then
      f = f or {}
      f[name] = true
    end
  end
  self.oreFilter = f
  self.oreCache = {}
  if self.scanOre then self:resetScan() end
end

function SmartDroneHome:isOreMod(modName)
  if not modName then return false end
  local cached = self.oreCache[modName]
  if cached ~= nil then return cached end
  local result
  if self.oreFilter then
    local ok, mc = pcall(root.modConfig, modName)
    local c = ok and type(mc) == "table" and (mc.config or mc) or {}
    result = type(c.itemDrop) == "string" and self.oreFilter[c.itemDrop] == true and not self.modBlacklist[modName]
  elseif self.modBlacklist[modName] then
    result = false
  elseif self.modWhitelist[modName] then
    result = true
  else
    local ok, mc = pcall(root.modConfig, modName)
    if ok and type(mc) == "table" then
      local c = mc.config or mc
      local drop = c.itemDrop
      result = type(drop) == "string" and drop ~= "" and not self.itemBlacklist[drop]
    else
      result = self.cfg.fallbackIfNoModConfig and true or false
    end
  end
  self.oreCache[modName] = result
  return result
end

function SmartDroneHome:isOreTile(p)
  local b = self.bad[tkey(p[1], p[2])]
  if b and self.t - b < BAD_TTL then return false end
  if not world.material(p, "foreground") then return false end
  if not self:isOreMod(world.mod(p, "foreground")) then return false end
  if world.isTileProtected then
    local ok, prot = pcall(world.isTileProtected, { p[1] + 0.5, p[2] + 0.5 })
    if ok and prot then return false end
  end
  return true
end

function SmartDroneHome:candidateState(p)
  local b = self.bad[tkey(p[1], p[2])]
  if b and self.t - b < BAD_TTL then return "gone" end
  local mat = world.material(p, "foreground")
  if mat == nil then return "unknown" end       -- не завантажено: довіряємо скануванню
  if mat == false then return "gone" end
  if not self:isOreMod(world.mod(p, "foreground")) then return "gone" end
  return "ore"
end

-- ---------- сканування ----------

function SmartDroneHome:resetScan()
  local o = self.getPos()
  -- кільця від центру: спершу найближчі тайли
  self.scan = { r = 0, i = 0, ox = math.floor(o[1]), oy = math.floor(o[2]) }
end

local function ringCell(r, i)
  if r == 0 then return 0, 0 end
  local side = 2 * r
  local seg, off = math.floor(i / side), i % side
  if seg == 0 then return -r + off, -r
  elseif seg == 1 then return r, -r + off
  elseif seg == 2 then return r - off, r
  else return -r, r - off end
end

local BLOCK = 32

function SmartDroneHome:advanceBlock()
  local sc = self.scan
  sc.block = nil
  sc.i = sc.i + 1
  if sc.i >= math.max(1, 8 * sc.r) then
    sc.i = 0
    sc.r = sc.r + 1
    if sc.r > math.ceil(self.radius / BLOCK) + 1 then self:resetScan() end
  end
end

function SmartDroneHome:stepScanBlocks(n)
  local R = self.radius
  local done = 0
  while done < n do
    local sc = self.scan
    if not sc.block then
      local bi, bj = ringCell(sc.r, sc.i)
      local x0, y0 = sc.ox + bi * BLOCK - BLOCK // 2, sc.oy + bj * BLOCK - BLOCK // 2
      -- найближча до центру точка блока: якщо вона поза радіусом - пропускаємо блок
      local nx = math.max(x0, math.min(sc.ox, x0 + BLOCK)) - sc.ox
      local ny = math.max(y0, math.min(sc.oy, y0 + BLOCK)) - sc.oy
      if nx * nx + ny * ny > R * R or y0 + BLOCK < 0 then
        self:advanceBlock()
        done = done + 1
      else
        sc.block = { x0 = x0, y0 = y0, k = 0, wait = 0 }
      end
    else
      local b = sc.block
      if not b.ready then
        local ok, res = true, true
        if world.loadRegion then ok, res = pcall(world.loadRegion, { b.x0, b.y0, b.x0 + BLOCK, b.y0 + BLOCK }) end
        if (not ok) or res ~= false then
          b.ready = true
        else
          b.wait = b.wait + 1
          if b.wait > 40 then self:advanceBlock() end
          return   -- чекаємо завантаження до наступного оновлення
        end
      end
      while done < n and b.k < BLOCK * BLOCK do
        local dx, dy = b.k % BLOCK, b.k // BLOCK
        b.k = b.k + 1
        done = done + 1
        local x, y = b.x0 + dx, b.y0 + dy
        local rx, ry = x - sc.ox, y - sc.oy
        if rx * rx + ry * ry <= R * R and y >= 0 then
          if world.xwrap then x = world.xwrap(x) end
          local p = { x, y }
          if self:isOreTile(p) then
            local key = tkey(p[1], p[2])
            if not self.candSet[key] then
              self.candSet[key] = true
              table.insert(self.candidates, p)
            end
          end
        end
      end
      if b.k >= BLOCK * BLOCK then self:advanceBlock() end
    end
  end
end

function SmartDroneHome:stepScan(n)
  if self.blockScan then return self:stepScanBlocks(n) end
  local R = self.radius
  local sc = self.scan
  -- рюкзак: якщо гравець відійшов, починаємо сканування з нового місця
  if self.mode == "owner" then
    local o = self.getPos()
    local d = world.distance({ sc.ox, sc.oy }, o)
    if d[1] * d[1] + d[2] * d[2] > 64 then self:resetScan(); sc = self.scan end
  end
  local done = 0
  while done < n do
    local dx, dy = ringCell(sc.r, sc.i)
    done = done + 1
    if dx * dx + dy * dy <= R * R and sc.oy + dy >= 0 then
      local x = sc.ox + dx
      if world.xwrap then x = world.xwrap(x) end
      local p = { x, sc.oy + dy }
      if self:isOreTile(p) then
        local key = tkey(p[1], p[2])
        if not self.candSet[key] then
          self.candSet[key] = true
          table.insert(self.candidates, p)
        end
      end
    end
    sc.i = sc.i + 1
    if sc.i >= math.max(1, 8 * sc.r) then
      sc.i = 0
      sc.r = sc.r + 1
      if sc.r > R then
        self:resetScan()
        return
      end
    end
  end
end

-- ---------- дрони ----------

function SmartDroneHome:droneCount(kind)
  local n = 0
  for _, d in pairs(self.drones) do
    if kind == nil or d.kind == kind then n = n + 1 end
  end
  return n
end

function SmartDroneHome:onPing(id, kind)
  if id == nil or self.ignore[id] then return false end
  kind = kind or 1
  if self.drones[id] then
    self.drones[id].t = self.t
    return true
  end
  local k = self.kinds[kind]
  if k and #self.pending[kind] > 0 and self:droneCount(kind) < k.count then
    table.remove(self.pending[kind], 1)
    self.drones[id] = { t = self.t, kind = kind }
    log("home %s: drone %s registered (%s/%s)", entity.id(), id, self:droneCount(), self.maxDrones)
    return true
  end
  return false
end

function SmartDroneHome:releaseAllOf(id)
  for k, c in pairs(self.claims) do
    if c.id == id then self.claims[k] = nil end
  end
end

function SmartDroneHome:onRequest(id, pos)
  if not self.drones[id] then return nil end
  self.drones[id].t = self.t
  self:releaseAllOf(id)
  local home = self.getPos()
  local maxHome = self.radius + 5
  local bestI, bestD
  local i = 1
  while i <= #self.candidates do
    local p = self.candidates[i]
    local key = tkey(p[1], p[2])
    local claimed = self.claims[key]
    if claimed and self.t - claimed.t > CLAIM_TTL then
      self.claims[key] = nil
      claimed = nil
    end
    if self:candidateState(p) == "gone" or vlen(world.distance({ p[1] + 0.5, p[2] + 0.5 }, home)) > maxHome then
      self.candSet[key] = nil
      table.remove(self.candidates, i)
    else
      if not claimed then
        local d = vlen(world.distance({ p[1] + 0.5, p[2] + 0.5 }, pos or home))
        if not bestD or d < bestD then bestI, bestD = i, d end
      end
      i = i + 1
    end
  end
  if not bestI then return nil end
  local p = self.candidates[bestI]
  self.claims[tkey(p[1], p[2])] = { id = id, t = self.t }
  return { p[1], p[2] }
end

function SmartDroneHome:onRelease(id, tile, bad)
  if not tile then return end
  local key = tkey(tile[1], tile[2])
  local c = self.claims[key]
  if c and c.id == id then self.claims[key] = nil end
  if bad then self.bad[key] = self.t end
end

-- один загиблий монстр - один збирач
function SmartDroneHome:onClaimLoot(id, mobId)
  if not self.drones[id] or mobId == nil then return false end
  for k, t in pairs(self.lootClaims) do
    if self.t - t > 30 then self.lootClaims[k] = nil end
  end
  if self.lootClaims[mobId] then return false end
  self.lootClaims[mobId] = self.t
  return true
end

-- є незайнята руда (для рішення "випускати шахтарів чи ні")
function SmartDroneHome:hasOreWork()
  local checked = 0
  for _, p in ipairs(self.candidates) do
    local c = self.claims[tkey(p[1], p[2])]
    if not c or self.t - c.t > CLAIM_TTL then
      local st = self:candidateState(p)
      if st ~= "gone" then return true end
    end
    checked = checked + 1
    if checked > 400 then return true end      -- довгий список: робота точно є
  end
  return false
end

function SmartDroneHome:wants(kind)
  if not self.hasWork then return true end
  local d = self.demand[kind]
  if d == nil then return true end
  return d
end

function SmartDroneHome:refreshDemand(dt)
  if not self.hasWork then return end
  self.demandTimer = self.demandTimer - dt
  if self.demandTimer > 0 then return end
  self.demandTimer = self.parkCfg.checkInterval or 1.0
  for i, k in ipairs(self.kinds) do
    local ok, w = pcall(self.hasWork, k.type, k.config, self)
    self.demand[i] = (not ok) or (w ~= false)      -- помилка перевірки = вважати, що робота є
  end
end

-- дрон питає, чи можна сховатися в станцію
function SmartDroneHome:onPark(id)
  local d = self.drones[id]
  if not d or not self.hasWork then return false end
  if self:wants(d.kind) then return false end
  self.drones[id] = nil
  self:releaseAllOf(id)
  log("home %s: drone %s parked (no work)", entity.id(), id)
  return true
end

function SmartDroneHome:spawnOne(kind)
  local k = self.kinds[kind]
  local p = self.spawnPos()
  local params = {
    homeId = entity.id(),
    homeMode = self.mode,
    dockPos = (self.mode == "dock") and self.getPos() or nil,
    droneConfig = k.config,
    droneKind = kind,
    persistent = false
  }
  table.insert(self.pending[kind], self.t)
  local ok, res = pcall(world.spawnMonster, k.type, { p[1], p[2] }, params)
  if ok then
    log("home %s (%s): spawnMonster('%s') at %s,%s -> %s", entity.id(), self.mode, k.type, p[1], p[2], res)
  else
    log("home %s (%s): spawnMonster FAILED: %s", entity.id(), self.mode, res)
  end
end

function SmartDroneHome:update(dt)
  self.t = self.t + dt

  for id, d in pairs(self.drones) do
    if self.t - d.t > DRONE_TTL then
      log("home %s: drone %s lost (no ping)", entity.id(), id)
      self.drones[id] = nil
      self:releaseAllOf(id)
      self.spawnCooldown = math.max(self.spawnCooldown, self.respawnTime)
    end
  end
  for _, pend in ipairs(self.pending) do
    while #pend > 0 and self.t - pend[1] > PENDING_TTL do
      log("home %s: spawned drone never checked in", entity.id())
      table.remove(pend, 1)
    end
  end

  if self.scanOre then self:stepScan(self.tilesPerUpdate) end
  self:refreshDemand(dt)

  self.spawnCooldown = self.spawnCooldown - dt
  if self.spawnCooldown <= 0 then
    for i, k in ipairs(self.kinds) do
      if self:wants(i) and self:droneCount(i) + #self.pending[i] < k.count then
        self:spawnOne(i)
        self.spawnCooldown = 0.75
        break
      end
    end
  end
end

function SmartDroneHome:dismissAll(playerId)
  local ids = {}
  for id in pairs(self.ignore) do ids[id] = true end
  for id in pairs(self.drones) do
    world.sendEntityMessage(id, "smartDrone_dismiss", playerId)
    ids[id] = true
  end
  self.drones = {}
  for i in ipairs(self.kinds) do self.pending[i] = {} end
  return ids
end
