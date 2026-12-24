-- Smart Drones: логістика станції.
-- Знаходить скрині біля логістичних маркерів і видає дронам завдання:
-- "візьми цей стак і віднеси в цю скриню".
require "/scripts/smartdrone/objutil.lua"

SmartDroneLogistics = {}
SmartDroneLogistics.__index = SmartDroneLogistics

local DOCK_NAMES = {
  smartdronedock = true, smartdronedock2 = true, smartdronedock3 = true, smartdronedock4 = true,
  smartcombatdock = true, smartcombatdock2 = true, smartcombatdock3 = true, smartcombatdock4 = true,
  smartlogisticshub = true, smartlogisticshub2 = true, smartlogisticshub3 = true, smartlogisticshub4 = true
}
local MARKER = "smartlogisticsmarker"

local function log(fmt, ...)
  if sb and sb.logInfo then sb.logInfo("[SmartDrones] " .. fmt, ...) end
end
local function dist2(a, b)
  local d = world.distance(a, b)
  return d[1] * d[1] + d[2] * d[2]
end

function SmartDroneLogistics.new(o)
  local l = setmetatable({}, SmartDroneLogistics)
  l.dockId = o.dockId
  l.getPos = o.getPos
  l.cfg = o.cfg or {}
  l.t = 0
  l.scanTimer = 0
  l.chests = {}          -- { id, pos, names = set, mainCat }
  l.noDest = {}          -- item name -> час, коли перевіряли востаннє
  l.catCache = {}
  l.fillEmpty = o.fillEmpty and true or false
  l.reserved = {}        -- chestId -> { [itemName] = час }: призначено, але вантаж ще в дорозі
  return l
end

function SmartDroneLogistics:category(name)
  local c = self.catCache[name]
  if c ~= nil then return c or nil end
  local ok, ic = pcall(root.itemConfig, name)
  c = ok and ic and ic.config and ic.config.category or false
  self.catCache[name] = c
  return c or nil
end

local function isContainer(id)
  local ok, size = pcall(world.containerSize, id)
  return ok and type(size) == "number" and size > 0
end

function SmartDroneLogistics:scan()
  local pos = self.getPos()
  local ok, markers = pcall(world.objectQuery, pos, self.cfg.radius or 60, { name = MARKER })
  local seen, chests = {}, {}
  if ok and markers then
    for _, m in ipairs(markers) do
      local mp = world.entityPosition(m)
      local linked = SmartDroneObj.allNear(mp, self.cfg.markerRadius or 2.5, function(id)
        local name = world.entityName(id)
        return id ~= self.dockId and id ~= m and not DOCK_NAMES[name] and name ~= MARKER
          and name ~= "smartlogisticssource" and name ~= "smartterminal" and isContainer(id)
      end)
      for _, best in ipairs(linked) do
        if not seen[best] then
          seen[best] = true
          local info = { id = best, pos = world.entityPosition(best), names = {}, cats = {} }
          local ok3, items = pcall(world.containerItems, best)
          if ok3 and items then
            for _, it in pairs(items) do
              info.names[it.name] = true
              local c = self:category(it.name)
              if c then info.cats[c] = (info.cats[c] or 0) + 1 end
            end
          end
          -- предмети, які вже везуть у цю скриню, вважаємо її вмістом (інакше після сканування
          -- вона виглядала б порожньою й отримала б ще один тип)
          for nm, tt in pairs(self.reserved[best] or {}) do
            if self.t - tt < 60 then
              info.names[nm] = true
              local c = self:category(nm)
              if c then info.cats[c] = (info.cats[c] or 0) + 1 end
            end
          end
          local top, topN
          for c, n in pairs(info.cats) do if not topN or n > topN then top, topN = c, n end end
          info.mainCat = top
          table.insert(chests, info)
        end
      end
    end
  end
  self.chests = chests
end

local function canFit(id, item)
  local ok, n = pcall(world.containerItemsCanFit, id, { name = item.name, count = item.count, parameters = item.parameters })
  if ok and type(n) == "number" then return n end
  return 0
end

-- найкраща скриня для предмета: спершу такий самий предмет, потім та сама категорія; ближча до станції
function SmartDroneLogistics:findDest(item)
  local home = self.getPos()
  local function pick(match)
    local best, bestD, bestFit
    for _, c in ipairs(self.chests) do
      if world.entityExists(c.id) and match(c) then
        local fit = canFit(c.id, item)
        if fit > 0 then
          local d = dist2(c.pos, home)
          if not bestD or d < bestD then best, bestD, bestFit = c, d, fit end
        end
      end
    end
    return best, bestFit
  end
  local c, fit = pick(function(ch) return ch.names[item.name] end)
  if c then return c, fit end
  local cat = self:category(item.name)
  if cat then
    c, fit = pick(function(ch) return ch.mainCat == cat end)
    if c then return c, fit end
  end
  -- режим "заповнювати порожні": найближча порожня прив'язана скриня стає скринею цього предмета
  if self.fillEmpty then
    c, fit = pick(function(ch) return next(ch.names) == nil end)
    if c then
      c.mainCat = c.mainCat or cat
      return c, fit
    end
  end
  return nil
end

function SmartDroneLogistics:update(dt)
  self.t = self.t + dt
  self.scanTimer = self.scanTimer - dt
  if self.scanTimer <= 0 then
    self.scanTimer = self.cfg.scanInterval or 3
    self:scan()
  end
end

-- завдання для дрона: { item =, chest =, pos = } або nil
function SmartDroneLogistics:requestJob()
  if #self.chests == 0 then return nil end
  local ok, size = pcall(world.containerSize, self.dockId)
  if not ok or not size then return nil end
  local retry = self.cfg.retryNoDest or 10
  for slot = 0, size - 1 do
    local it = world.containerItemAt(self.dockId, slot)
    if it and it.name then
      local last = self.noDest[it.name]
      if not (last and self.t - last < retry) then
        local dest, fit = self:findDest(it)
        if dest then
          local take = math.min(it.count or 1, fit)
          local got = world.containerTakeNumItemsAt(self.dockId, slot, take)
          if got and got.name then
            dest.names[got.name] = true
            self.reserved[dest.id] = self.reserved[dest.id] or {}
            self.reserved[dest.id][got.name] = self.t
            return { item = got, chest = dest.id, pos = dest.pos }
          end
        else
          self.noDest[it.name] = self.t
        end
      end
    end
  end
  return nil
end

-- чи є що розкласти: як requestJob, але нічого не забирає
function SmartDroneLogistics:hasJob()
  if #self.chests == 0 then return false end
  local ok, size = pcall(world.containerSize, self.dockId)
  if not ok or not size then return false end
  local retry = self.cfg.retryNoDest or 10
  for slot = 0, size - 1 do
    local it = world.containerItemAt(self.dockId, slot)
    if it and it.name then
      local last = self.noDest[it.name]
      if not (last and self.t - last < retry) then
        if self:findDest(it) then return true end
        self.noDest[it.name] = self.t
      end
    end
  end
  return false
end

-- дрон повертає те, що не вдалося покласти
function SmartDroneLogistics:returnItem(item)
  if not item or not item.name then return end
  local ok, rest = pcall(world.containerAddItems, self.dockId, item)
  if ok and rest and (rest.count or 0) > 0 then world.spawnItem(rest, self.getPos()) end
  if not ok then world.spawnItem(item, self.getPos()) end
end
