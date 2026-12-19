-- Smart Drones: планувальник будівництва (рюкзак-будівельник).
-- Завдання: два кути, фігура (fill | frame | room), режим шарів (both | fg | bg),
-- блоки для переднього шару (fgItem) і задньої стіни (bgItem), двері (для кімнати).
-- Черга: найближчий тайл, нижні й задній план раніше; зайняті тайли пропускаються, нічого не ламається.
require "/scripts/smartdrone/buildshape.lua"

SmartDroneBuild = {}
SmartDroneBuild.__index = SmartDroneBuild

local MAX_TRIES = 8         -- після стількох невдач тайл вважається неможливим
local FAILED_RETRY = 15     -- с між спробами «невдалих» тайлів
local RETRY_DELAY = 2       -- с між спробами одного тайла (чекаємо, поки з'явиться опора)
local MISSING_RECHECK = 4
local CLAIM_TTL = 40        -- с: дрон зник із тайлом (перебудова, смерть) — тайл знову вільний   -- с, через скільки знову пробувати предмет, якого не було в інвентарі

local function key(x, y, layer) return x .. "," .. y .. "," .. layer end

function SmartDroneBuild.new(o)
  local b = setmetatable({}, SmartDroneBuild)
  b.getPos = o.getPos
  b.droneCount = o.droneCount
  b.carriedBy = o.carriedBy
  b.getRadius = o.getRadius or function() return o.radius or 40 end
  b.t = 0
  b.tiles = {}
  b.index = {}
  b.jobId = nil
  b.missing = {}       -- item -> час, коли бракувало
  return b
end

function SmartDroneBuild:materialFor(item)
  return SmartBuildShape.materialFor(item)
end

function SmartDroneBuild:setJob(job)
  if type(job) ~= "table" or not job.active or type(job.a) ~= "table" or type(job.b) ~= "table" then
    self.job = nil
    return
  end
  local sig = table.concat({ tostring(job.id), job.a[1], job.a[2], job.b[1], job.b[2], tostring(job.shape),
    tostring(job.layers), tostring(job.fgItem), tostring(job.bgItem), tostring(job.door) }, "|")
  if sig == self.jobSig and self.job then self.job = job return end
  self.job = job
  self.jobSig = sig
  self.jobId = job.id
  self:plan()
end

function SmartDroneBuild:plan()
  local tiles, index = {}, {}
  for _, p in ipairs(SmartBuildShape.tiles(self.job)) do
    local k = key(p.x, p.y, p.layer)
    if not index[k] then
      local t = { x = p.x, y = p.y, layer = p.layer, item = p.item, state = "todo", tries = 0, retryAt = 0 }
      index[k] = t
      table.insert(tiles, t)
    end
  end
  self.tiles, self.index = tiles, index
  self.missing = {}
end

function SmartDroneBuild:update(dt) self.t = self.t + dt end

local function occupied(t)
  local m = world.material({ t.x, t.y }, t.layer)
  return m ~= nil and m ~= false
end

-- тайл для дрона: найближчий доступний; спершу той самий блок, що дрон уже несе
function SmartDroneBuild:request(droneId, dronePos, carriedItems)
  local carrying = {}
  if type(carriedItems) == "table" then
    for _, n in pairs(carriedItems) do carrying[n] = true end
  elseif type(carriedItems) == "string" then
    carrying[carriedItems] = true
  end
  if not self.job then return nil end
  local home = self.getPos()
  local radius = self.getRadius()
  local best, bestScore
  for _, t in ipairs(self.tiles) do
    if t.claim == droneId or (t.claim and self.t - (t.claimAt or 0) > CLAIM_TTL) then t.claim = nil end
    local open = (t.state == "todo") or (t.state == "failed" and t.reason ~= "notblock")
    if open and not t.claim and self.t >= t.retryAt then
      local miss = self.missing[t.item]
      if not (miss and self.t - miss < MISSING_RECHECK) then
        local c = { t.x + 0.5, t.y + 0.5 }
        local dh = world.distance(c, home)
        if dh[1] * dh[1] + dh[2] * dh[2] <= radius * radius then
          if world.material(c, t.layer) == nil then
            -- ділянка не завантажена: пропускаємо зараз
          elseif occupied(t) then
            t.state = "skipped"      -- там уже щось є: не чіпаємо
          else
            local d = world.distance(c, dronePos)
            local score = d[1] * d[1] + d[2] * d[2] + t.y * 4 + (t.layer == "background" and 0 or 2000)
            -- спершу тайли з блоками, які дрон уже несе (менше польотів до гравця)
            if next(carrying) and not carrying[t.item] then score = score + 1e6 end
            if not bestScore or score < bestScore then best, bestScore = t, score end
          end
        end
      end
    end
  end
  if not best then return nil end
  local mat = self:materialFor(best.item)
  if not mat then
    best.state = "failed"
    best.reason = "notblock"
    return self:request(droneId, dronePos, carriedItems)
  end
  best.claim = droneId
  best.claimAt = self.t
  -- скільки блоків брати: рівна частка того, що лишилось, щоб один дрон не забрав усе
  local left = 0
  for _, t in ipairs(self.tiles) do
    if t.state == "todo" and t.item == best.item then left = left + 1 end
  end
  local n = math.max(1, (self.droneCount and self.droneCount()) or 1)
  local take = math.max(1, math.ceil(left / n))
  return { x = best.x, y = best.y, layer = best.layer, item = best.item, material = mat, take = take }
end

-- звіт дрона: ok | "exists" | "noBlocks" | "fail"
function SmartDroneBuild:report(droneId, tile, result)
  if type(tile) ~= "table" then return end
  local t = self.index[key(tile.x, tile.y, tile.layer)]
  if not t then return end
  t.claim = nil
  if result == "ok" or result == "exists" then
    t.state = (result == "ok") and "placed" or "skipped"
    self:wakeNeighbors(t)
  elseif result == "noBlocks" then
    if not (self.carriedBy and self.carriedBy(t.item)) then self.missing[t.item] = self.t end
    t.retryAt = self.t + 1
  else
    t.tries = t.tries + 1
    t.retryAt = self.t + RETRY_DELAY
    if t.tries >= MAX_TRIES then
      -- не виходить: позначити невдалим, але зрідка пробувати знову (гравець міг відійти)
      t.state = "failed"
      t.retryAt = self.t + FAILED_RETRY
    end
  end
end

-- новий блок — нова опора: сусіди, які раніше не ставилися, пробуємо знову
function SmartDroneBuild:wakeNeighbors(t)
  for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 0, 0 } }) do
    for _, layer in ipairs({ "foreground", "background" }) do
      local n = self.index[key(t.x + d[1], t.y + d[2], layer)]
      if n and n ~= t and (n.state == "failed" and n.reason ~= "notblock" or n.state == "todo") then
        n.state = "todo"
        n.tries = 0
        n.retryAt = 0
      end
    end
  end
end

function SmartDroneBuild:status()
  if not self.job then return { active = false } end
  local s = { active = true, id = self.jobId, total = #self.tiles, placed = 0, skipped = 0, failed = 0, notblock = 0, todo = 0, far = 0, missing = {}, need = {} }
  local home, radius = self.getPos(), self.getRadius()
  for _, t in ipairs(self.tiles) do
    if t.state == "failed" and t.reason == "notblock" then
      s.notblock = (s.notblock or 0) + 1
    else
      s[t.state] = (s[t.state] or 0) + 1
    end
    if t.state == "todo" then
      s.need[t.item] = (s.need[t.item] or 0) + 1
      local d = world.distance({ t.x + 0.5, t.y + 0.5 }, home)
      if d[1] * d[1] + d[2] * d[2] > radius * radius then s.far = s.far + 1 end
    end
  end
  for item, tt in pairs(self.missing) do
    if self.t - tt < MISSING_RECHECK * 2 and s.need[item] then table.insert(s.missing, item) end
  end
  table.sort(s.missing)
  s.done = (s.todo == 0)
  return s
end
