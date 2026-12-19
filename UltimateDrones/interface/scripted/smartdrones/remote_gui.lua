-- Smart Drones: вікно пульта. Налаштування зберігаються в персонажі.
local PROP = "smartdrones_settings"
local FIELDS = { pack = { "flySpeed", "workRadius", "drillTime", "perLevel", "idleMinutes" },
                 dock = { "flySpeed", "workRadius", "drillTime", "perLevel" } }
local DOCKS = { "smartdronedock", "smartdronedock2", "smartdronedock3", "smartdronedock4",
                "smartcombatdock", "smartcombatdock2", "smartcombatdock3", "smartcombatdock4" }

local function loadSettings()
  local s = player.getProperty(PROP)
  if type(s) ~= "table" then s = {} end
  if type(s.pack) ~= "table" then s.pack = {} end
  if type(s.dock) ~= "table" then s.dock = {} end
  return s
end

local function fmt(field, v)
  if v == nil then return "^gray;файл" end
  if field == "drillTime" then return string.format("%.1f с", v) end
  if field == "idleMinutes" then return v <= 0 and "^gray;вимк" or string.format("%d хв", math.floor(v + 0.5)) end
  return tostring(math.floor(v + 0.5))
end

local function refresh()
  widget.setText("hidePack", self.s.pack.hidden and "^orange;Дрони: сховані" or "Дрони: показані")
  for _, sec in ipairs({ "pack", "dock" }) do
    for _, f in ipairs(FIELDS[sec]) do
      widget.setText("val_" .. sec .. "_" .. f, fmt(f, self.s[sec][f]))
    end
  end
end

-- одразу повідомити станції поруч (інакше вони підхоплять зміни за ~5 с)
local function pushToDocks()
  local pos = world.entityPosition(player.id())
  if not pos then return 0 end
  local n = 0
  for _, name in ipairs(DOCKS) do
    local ok, ids = pcall(world.objectQuery, pos, 150, { name = name })
    if ok and ids then
      for _, id in ipairs(ids) do
        world.sendEntityMessage(id, "smartDrone_applySettings", self.s.dock)
        n = n + 1
      end
    end
  end
  return n
end

local function save()
  player.setProperty(PROP, self.s)
  local n = pushToDocks()
  widget.setText("status", n > 0 and string.format("^green;Збережено. Станцій поруч оновлено: %d", n) or "^green;Збережено")
end

function init()
  local ok, c = pcall(root.assetJson, "/smartdrones.config")
  self.ranges = (ok and type(c) == "table" and c.remote) or {}
  self.s = loadSettings()
  refresh()
end

function onStep(_, data)
  if type(data) ~= "table" then return end
  local sec, f, dir = data.s, data.f, data.d
  local r = (self.ranges[sec] or {})[f]
  if not r then return end
  local cur = self.s[sec][f]
  local v
  if cur == nil then
    v = r.start                      -- перше натискання: стартове значення
  else
    v = cur + dir * r.step
  end
  if f == "drillTime" then v = math.floor(v * 10 + 0.5) / 10 else v = math.floor(v + 0.5) end
  if r.min and v < r.min then v = r.min end
  if r.max and v > r.max then v = r.max end
  self.s[sec][f] = v
  refresh()
  save()
end

function onReset(_, data)
  if type(data) ~= "table" then return end
  self.s[data.s][data.f] = nil
  refresh()
  save()
end

function onToggleHide()
  if self.s.pack.hidden then self.s.pack.hidden = nil else self.s.pack.hidden = true end
  refresh()
  save()
end

function onResetAll()
  self.s.pack = {}
  self.s.dock = {}
  refresh()
  save()
end

function onModules()
  player.interact("ScriptPane", "/interface/scripted/smartdrones/modules.config", player.id())
end

function close()
  pane.dismiss()
end

function onBuild()
  player.interact("ScriptPane", "/interface/scripted/smartdrones/build.config", player.id())
end
