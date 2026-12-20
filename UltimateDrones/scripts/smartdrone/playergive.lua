-- Smart Drones: скрипт гравця.
--  * приймає видобуток від дронів рюкзака й кладе в інвентар
--  * віддає налаштування пульта, збережені в персонажі
--  * віддає ефекти додаткових модулів з одягненого рюкзака дронів
local SETTINGS_PROPERTY = "smartdrones_settings"
local PACKS = {
  smartdronepack = 1, smartdronepack2 = 2, smartdronepack3 = 3, smartdronepack4 = 4,
  smartcombatpack = 1, smartcombatpack2 = 2, smartcombatpack3 = 3, smartcombatpack4 = 4,
  smartcombopack = 1, smartcombopack2 = 2, smartcombopack3 = 3, smartcombopack4 = 4,
  smartbuilderpack = 1, smartbuilderpack2 = 2, smartbuilderpack3 = 3, smartbuilderpack4 = 4
}
local BUILD_PROPERTY = "smartdrones_build"

local function extraSlots(level)
  local ok, c = pcall(root.assetJson, "/smartdrones.config")
  local t = ok and c and c.modules and c.modules.extraSlots or {}
  return tonumber(t[tostring(level)]) or (level - 1)
end

-- ефекти додаткових модулів (лише в межах слотів, які дає рівень рюкзака)
require "/scripts/smartdrone/modstore.lua"

local function moduleEffects()
  local b = player.equippedItem("back")
  if not (b and PACKS[b.name]) then return {}, "" end
  local mods = SmartDroneModStore.get(b)
  local effects, keyParts, seen = {}, {}, {}
  for i = 1, extraSlots(PACKS[b.name]) do
    local m = mods[i]
    if type(m) == "table" and m.name then
      local aug = type(m.parameters) == "table" and m.parameters.augment or nil
      if not aug then
        local ok, c = pcall(root.itemConfig, m.name)
        aug = ok and c and c.config and c.config.augment
      end
      if type(aug) == "table" and aug.type == "back" then
        for _, e in ipairs(aug.effects or {}) do
          local k = type(e) == "string" and e or (e.stat and (e.stat .. ":" .. tostring(e.amount or e.baseMultiplier))) or tostring(e)
          if not seen[k] then
            seen[k] = true
            effects[#effects + 1] = e
            keyParts[#keyParts + 1] = k
          end
        end
      end
    end
  end
  table.sort(keyParts)
  return effects, table.concat(keyParts, "|")
end

function init()
  message.setHandler("smartDrone_give", function(_, _, items)
    if type(items) ~= "table" then return false end
    for _, item in ipairs(items) do
      if item and item.name then player.giveItem(item) end
    end
    return true
  end)
  message.setHandler("smartDrone_getSettings", function()
    local s = player.getProperty(SETTINGS_PROPERTY)
    if type(s) ~= "table" then s = {} end
    local effects, key = moduleEffects()
    local build = player.getProperty(BUILD_PROPERTY)
    return { pack = s.pack or {}, dock = s.dock or {}, modules = effects, modulesKey = key,
             build = (type(build) == "table") and build or nil }
  end)
  -- будівельний дрон бере блоки з інвентаря: віддає, скільки реально взято
  message.setHandler("smartDrone_takeBlocks", function(_, _, item, count)
    if type(item) ~= "string" or type(count) ~= "number" or count < 1 then return 0 end
    local have = player.hasCountOfItem({ name = item, count = 1 }) or 0
    local n = math.min(math.floor(count), have)
    if n <= 0 then return 0 end
    if player.consumeItem({ name = item, count = n }) then return n end
    return 0
  end)
end

-- ефекти додаткових модулів знімаються тут, а не в ефекті рюкзака (там це вішає гру)
local MODULES_CATEGORY = "smartdronemodules"
local checkTimer, hadPack = 0, nil
function update(dt)
  checkTimer = checkTimer - (dt or 0)
  if checkTimer > 0 then return end
  checkTimer = 0.5
  local b = player.equippedItem("back")
  local has = (b and PACKS[b.name]) and true or false
  if has ~= hadPack then
    if not has and status and status.clearPersistentEffects then
      pcall(status.clearPersistentEffects, MODULES_CATEGORY)
    end
    hadPack = has
  end
end

