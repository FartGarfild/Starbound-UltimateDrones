-- Smart Drones: вантажні рейси логістичної станції (хаба).
-- Знає точки 'Звідки' (реєстр у властивості світу), видає дронам рейси,
-- пам'ятає, де було порожньо, і за потреби тримає джерела завантаженими.
require "/scripts/smartdrone/sources.lua"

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
