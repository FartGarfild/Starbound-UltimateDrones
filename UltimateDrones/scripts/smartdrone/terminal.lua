-- Smart Drones: термінал складу — спільний вміст мережі станції.
-- Мережа = сховище станції + скрині біля маркерів «Куди» в її логістичному радіусі
-- (ті самі, куди розкладають сортувальники). Предмети показуються разом, як у Refined Storage.
require "/scripts/smartdrone/logistics.lua"

SmartDroneTerminal = {}
SmartDroneTerminal.__index = SmartDroneTerminal

local HUBS = { "smartlogisticshub4", "smartlogisticshub3", "smartlogisticshub2", "smartlogisticshub" }
local STATIONS = { "smartdronedock", "smartdronedock2", "smartdronedock3", "smartdronedock4",
  "smartcombatdock", "smartcombatdock2", "smartcombatdock3", "smartcombatdock4" }

local function cfgAll()
  local ok, c = pcall(root.assetJson, "/smartdrones.config")
  return (ok and type(c) == "table") and c or {}
end

local function copy(v)
  if type(v) ~= "table" then return v end
  local r = {}
  for k, x in pairs(v) do r[k] = copy(x) end
  return r
end

-- однакові предмети з однаковими параметрами — одна позиція
local function sameParams(a, b)
  local function empty(p) return p == nil or (type(p) == "table" and next(p) == nil) end
  if empty(a) and empty(b) then return true end
  if empty(a) or empty(b) then return false end
  return sb.printJson(a) == sb.printJson(b)
end
SmartDroneTerminal.sameParams = sameParams

function SmartDroneTerminal.new(o)
  local t = setmetatable({}, SmartDroneTerminal)
  local all = cfgAll()
  t.cfg = all.terminal or {}
  t.logCfg = all.logistics or {}
  t.getPos = o.getPos
  t.selfId = o.selfId
  return t
end

local function nearestOf(names, pos, radius)
  local best, bestD
  for _, n in ipairs(names) do
    local ok, ids = pcall(world.objectQuery, pos, radius, { name = n })
    if ok and ids then
      for _, id in ipairs(ids) do
        local p = world.entityPosition(id)
        if p then
          local d = world.distance(p, pos)
          d = d[1] * d[1] + d[2] * d[2]
          if not bestD or d < bestD then best, bestD = id, d end
        end
      end
    end
  end
  return best
end

-- знайти станцію й скрині її мережі; повертає true, якщо мережа є
function SmartDroneTerminal:refresh()
  local pos = self.getPos()
  local r = self.cfg.linkRadius or 200
  local hub = nearestOf(HUBS, pos, r) or nearestOf(STATIONS, pos, r)
  self.hub = hub
  self.containers = {}
  if not hub then return false end
  local hubPos = world.entityPosition(hub)
  if self.cfg.keepLoaded ~= false and world.loadRegion then
    local R = (self.logCfg.radius or 60) + 4
    pcall(world.loadRegion, { hubPos[1] - R, hubPos[2] - R, hubPos[1] + R, hubPos[2] + R })
  end
  local L = SmartDroneLogistics.new({ dockId = hub, getPos = function() return hubPos end, cfg = self.logCfg })
  L:scan()
  self.logistics = L
  table.insert(self.containers, hub)                 -- сховище станції — перше
  for _, c in ipairs(L.chests) do
    if c.id ~= self.selfId then table.insert(self.containers, c.id) end
  end
  return true
end

function SmartDroneTerminal:hubName()
  if not self.hub then return nil end
  local ok, n = pcall(world.entityName, self.hub)
  return ok and n or nil
end

-- спільний список: { {name, count, parameters}, ... }
function SmartDroneTerminal:list()
  local out = {}
  for _, id in ipairs(self.containers or {}) do
    local ok, items = pcall(world.containerItems, id)
    if ok and type(items) == "table" then
      for _, it in pairs(items) do
        if it and it.name and (it.count or 0) > 0 then
          local found
          for _, e in ipairs(out) do
            if e.name == it.name and sameParams(e.parameters, it.parameters) then found = e break end
          end
          if found then
            found.count = found.count + it.count
          else
            table.insert(out, { name = it.name, count = it.count, parameters = copy(it.parameters) })
          end
        end
      end
    end
  end
  return out
end

-- забрати до count штук (спершу зі скринь, потім зі сховища станції)
function SmartDroneTerminal:take(item, count)
  if type(item) ~= "table" or not item.name then return nil end
  local want = math.floor(count or 1)
  local got = 0
  local order = {}
  for i = #(self.containers or {}), 1, -1 do table.insert(order, self.containers[i]) end
  for _, id in ipairs(order) do
    if got >= want then break end
    local ok, items = pcall(world.containerItems, id)
    local size = (ok and items) and (world.containerSize(id) or 0) or 0
    for slot = 0, size - 1 do
      if got >= want then break end
      local ok2, it = pcall(world.containerItemAt, id, slot)
      if ok2 and it and it.name == item.name and sameParams(it.parameters, item.parameters) then
        local n = math.min(it.count, want - got)
        local ok3, taken = pcall(world.containerTakeNumItemsAt, id, slot, n)
        if ok3 and taken and (taken.count or 0) > 0 then got = got + taken.count end
      end
    end
  end
  if got <= 0 then return nil end
  return { name = item.name, count = got, parameters = copy(item.parameters) }
end

local function addTo(id, item)
  local ok, left = pcall(world.containerAddItems, id, item)
  if not ok then return item end
  return left
end

-- покласти: скриня з таким самим предметом -> сховище станції -> скриня тієї ж категорії -> будь-яка
-- повертає залишок (nil, якщо все вмістилось)
function SmartDroneTerminal:put(item)
  if type(item) ~= "table" or not item.name or (item.count or 0) <= 0 then return nil end
  local left = copy(item)
  local L = self.logistics
  local function tryIds(ids)
    for _, id in ipairs(ids) do
      if not left then return end
      left = addTo(id, left)
      if left and (left.count or 0) <= 0 then left = nil end
    end
  end
  if L then
    local same, cat, other = {}, {}, {}
    local c = L:category(item.name)
    for _, ch in ipairs(L.chests) do
      local okI, items = pcall(world.containerItems, ch.id)
      local has, catHit = false, false
      for _, it in pairs((okI and items) or {}) do
        if it.name == item.name then has = true end
        if c and L:category(it.name) == c then catHit = true end
      end
      if has then table.insert(same, ch.id) elseif catHit then table.insert(cat, ch.id) else table.insert(other, ch.id) end
    end
    tryIds(same)
    if left and self.hub then tryIds({ self.hub }) end
    tryIds(cat)
    tryIds(other)
  elseif self.hub then
    tryIds({ self.hub })
  end
  return left
end
