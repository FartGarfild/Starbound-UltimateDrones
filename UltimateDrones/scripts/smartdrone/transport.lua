-- Smart Drones: вантажні рейси логістичної станції (хаба).
-- Знає точки 'Звідки' (реєстр у властивості світу), видає дронам рейси,
-- пам'ятає, де було порожньо, і за потреби тримає джерела завантаженими.
require "/scripts/smartdrone/sources.lua"
require "/scripts/smartdrone/objutil.lua"

SmartDroneTransport = {}
SmartDroneTransport.__index = SmartDroneTransport

local function log(fmt, ...)
  if sb and sb.logInfo then sb.logInfo("[SmartDrones] " .. fmt, ...) end
end
local function key(p) return math.floor(p[1]) .. "," .. math.floor(p[2]) end
local function dist2(a, b)
  local d = world.distance(a, b)
  return d[1] * d[1] + d[2] * d[2]
end

function SmartDroneTransport.new(o)
  local tr = setmetatable({}, SmartDroneTransport)
  tr.hubId = o.hubId
  tr.getPos = o.getPos
  tr.radius = o.radius or 300
  tr.cfg = o.cfg or {}
  tr.destPositions = o.destPositions      -- function() -> позиції скринь 'Куди' біля хаба
  tr.t = 0
  tr.refresh = 0
  tr.keepTimer = 0
  tr.sources = {}       -- key -> { pos, lastVisit, emptyUntil, claimedBy }
  return tr
end

function SmartDroneTransport:refreshSources()
  local home = self.getPos()
  local seen = {}
  for k, p in pairs(SmartDroneSources.all()) do
    if type(p) == "table" and p[1] and dist2(p, home) <= self.radius * self.radius then
      seen[k] = true
      if not self.sources[k] then self.sources[k] = { pos = { p[1], p[2] }, lastVisit = -1000, emptyUntil = 0 } end
    end
  end
  for k in pairs(self.sources) do
    if not seen[k] then self.sources[k] = nil end
  end
end

function SmartDroneTransport:update(dt)
  self.t = self.t + dt
  self.refresh = self.refresh - dt
  if self.refresh <= 0 then
    self.refresh = 5
    self:refreshSources()
  end
  -- тримати джерела завантаженими (щоб далека шахта працювала й поки дрона там немає)
  if self.cfg.keepSourcesLoaded and world.loadRegion then
    self.keepTimer = self.keepTimer - dt
    if self.keepTimer <= 0 then
      self.keepTimer = 1.0
      for _, s in pairs(self.sources) do
        pcall(world.loadRegion, { s.pos[1] - 12, s.pos[2] - 12, s.pos[1] + 12, s.pos[2] + 12 })
      end
    end
  end
end

-- рейс: найдовше не відвідане джерело, яке не порожнє і не зайняте іншим дроном
function SmartDroneTransport:requestJob(droneId)
  for _, s in pairs(self.sources) do
    if s.claimedBy == droneId then s.claimedBy = nil end
  end
  local best
  for _, s in pairs(self.sources) do
    if s.claimedBy and self.t - (s.claimedAt or 0) > 180 then s.claimedBy = nil end   -- дрон загинув у рейсі
    if not s.claimedBy and self.t >= s.emptyUntil then
      if not best or s.lastVisit < best.lastVisit then best = s end
    end
  end
  if not best then return nil end
  best.claimedBy = droneId
  best.claimedAt = self.t
  local avoid = self.destPositions and self.destPositions() or {}
  return { pos = best.pos, avoid = avoid }
end

-- заглянути в джерело без дрона: true - щось лежить / не знаємо, false - точно порожньо
local function hasItems(id)
  local ok, items = pcall(world.containerItems, id)
  if not ok or type(items) ~= "table" then return false end
  for _, it in pairs(items) do
    if type(it) == "table" and it.name then return true end
  end
  return false
end

function SmartDroneTransport:peek(s)
  if world.material(s.pos, "foreground") == nil and world.material(s.pos, "background") == nil then
    return true                                   -- ділянка не завантажена: хай летить і подивиться
  end
  local ok, markers = pcall(world.objectQuery, { s.pos[1] + 0.5, s.pos[2] + 0.5 }, 1.5, { name = "smartlogisticssource" })
  if not ok or not markers or #markers == 0 then return true end   -- маркер зник: дрон це підтвердить
  local mp = world.entityPosition(markers[1])
  local found = false
  local avoid = self.destPositions and self.destPositions() or {}
  SmartDroneObj.allNear(mp, self.cfg.markerRadius or 2.5, function(id)
    if found or id == markers[1] or id == self.hubId then return false end
    local name = world.entityName(id)
    if name == "smartlogisticsmarker" or name == "smartlogisticssource" then return false end
    -- ті самі винятки, що й у дрона (findSource): інші хаби і скрині, позначені ще й 'Куди';
    -- інакше хаб щоразу випускав би дронів до скрині, яку вони не чіпають
    if type(name) == "string" and name:find("^smartlogisticshub") then return false end
    local cp = world.entityPosition(id)
    for _, d in ipairs(avoid) do
      if cp and dist2(cp, d) < 0.25 then return false end
    end
    if hasItems(id) then found = true end
    return false
  end)
  return found
end

-- чи є куди летіти: незайняте джерело, де, судячи з усього, щось лежить
function SmartDroneTransport:hasJob()
  for _, s in pairs(self.sources) do
    if not s.claimedBy and self.t >= s.emptyUntil and self.t >= (s.peekUntil or 0) then
      if self:peek(s) then return true end
      s.peekUntil = self.t + (self.cfg.peekInterval or 3)
    end
  end
  return false
end

-- звіт дрона: скільки забрав; "gone" - маркера там уже немає
function SmartDroneTransport:visited(droneId, pos, took, gone)
  local k = key(pos)
  local s = self.sources[k]
  if gone then
    SmartDroneSources.unregister(pos)
    self.sources[k] = nil
    log("hub %s: source %s removed (no marker there)", tostring(self.hubId), k)
    return
  end
  if not s then return end
  s.lastVisit = self.t
  s.claimedBy = nil
  if (took or 0) <= 0 then s.emptyUntil = self.t + (self.cfg.sourceEmptyRetry or 15) end
end

function SmartDroneTransport:release(droneId)
  for _, s in pairs(self.sources) do
    if s.claimedBy == droneId then s.claimedBy = nil end
  end
end
