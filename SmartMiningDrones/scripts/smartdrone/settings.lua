-- Smart Drones: читання спільного файлу параметрів /smartdrones.config
SmartDroneSettings = {}

local cache = nil
function SmartDroneSettings.all()
  if cache then return cache end
  local ok, c = pcall(root.assetJson, "/smartdrones.config")
  if ok and type(c) == "table" then
    cache = c
  else
    if sb and sb.logError then sb.logError("[SmartDrones] cannot read /smartdrones.config: %s", tostring(c)) end
    cache = { tiers = {}, protections = {} }
  end
  return cache
end

function SmartDroneSettings.tier(key)
  local t = (SmartDroneSettings.all().tiers or {})[key]
  if not t and sb and sb.logError then sb.logError("[SmartDrones] no tier '%s' in /smartdrones.config", tostring(key)) end
  return t or {}
end

-- список типів дронів для SmartDroneHome: { type, count, config }
function SmartDroneSettings.kinds(t, defaultType)
  local kinds = {}
  if t.kinds then
    for _, k in ipairs(t.kinds) do
      table.insert(kinds, { type = k.type, count = (k.count == nil) and 1 or k.count, config = k.drone or {} })
    end
  else
    table.insert(kinds, { type = t.type or defaultType, count = (t.count == nil) and 1 or t.count, config = t.drone or {} })
  end
  return kinds
end

function SmartDroneSettings.hasMiners(kinds)
  for _, k in ipairs(kinds) do
    if k.type == "smartminingdrone" then return true end
  end
  return false
end

function SmartDroneSettings.protections(id)
  if id == nil then return {} end
  return (SmartDroneSettings.all().protections or {})[tostring(id)] or {}
end

-- ---------- налаштування персонажа (пульт) ----------

SmartDroneSettings.PROPERTY = "smartdrones_settings"

local function deepcopy(v)
  if type(v) ~= "table" then return v end
  local r = {}
  for k, x in pairs(v) do r[k] = deepcopy(x) end
  return r
end
SmartDroneSettings.deepcopy = deepcopy

function SmartDroneSettings.levelOf(key)
  return tonumber(tostring(key or ""):match("(%d)$")) or 1
end

-- обмежити значення межами з розділу "remote"
function SmartDroneSettings.clamp(section, field, v)
  local spec = ((SmartDroneSettings.all().remote or {})[section] or {})[field]
  if type(v) ~= "number" then return nil end
  if spec then
    if spec.min and v < spec.min then v = spec.min end
    if spec.max and v > spec.max then v = spec.max end
  end
  return v
end

-- t: рівень з файлу; ov: { flySpeed, workRadius, drillTime, perLevel } (будь-яке може бути nil)
function SmartDroneSettings.applyOverrides(t, ov, level, section)
  local c = deepcopy(t)
  if type(ov) ~= "table" then return c end
  local speed = SmartDroneSettings.clamp(section, "flySpeed", ov.flySpeed)
  local radius = SmartDroneSettings.clamp(section, "workRadius", ov.workRadius)
  local drill = SmartDroneSettings.clamp(section, "drillTime", ov.drillTime)
  local perLevel = SmartDroneSettings.clamp(section, "perLevel", ov.perLevel)
  local function patch(d, isMiner)
    if speed then d.flySpeed = speed end
    if radius then d.workRadius = radius end
    if drill and isMiner then d.drillTime = drill end
  end
  -- дрони сховані в рюкзак: жодного дрона (захисти рюкзака лишаються)
  if ov.hidden == true then
    if c.kinds then for _, k in ipairs(c.kinds) do k.count = 0 end else c.count = 0 end
    return c
  end
  if c.kinds then
    for _, k in ipairs(c.kinds) do
      k.drone = k.drone or {}
      patch(k.drone, k.type == "smartminingdrone")
    end
    if perLevel then
      local total = math.floor(perLevel) * level
      local n = #c.kinds
      local each = math.floor(total / n)
      for i, k in ipairs(c.kinds) do
        k.count = math.max(1, each + ((i <= total % n) and 1 or 0))
      end
    end
  else
    c.drone = c.drone or {}
    patch(c.drone, c.type == "smartminingdrone")
    if perLevel then c.count = math.max(1, math.floor(perLevel) * level) end
  end
  return c
end

-- однакові налаштування? (щоб не перебудовувати дім без потреби)
function SmartDroneSettings.same(a, b)
  a, b = a or {}, b or {}
  for _, f in ipairs({ "flySpeed", "workRadius", "drillTime", "perLevel", "hidden" }) do
    if a[f] ~= b[f] then return false end
  end
  return true
end
