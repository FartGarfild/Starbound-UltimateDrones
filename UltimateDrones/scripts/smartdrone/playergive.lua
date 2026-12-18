-- Smart Drones: скрипт гравця.
--  * приймає видобуток від дронів рюкзака й кладе в інвентар
--  * віддає налаштування пульта, збережені в персонажі
--  * віддає ефекти додаткових модулів з одягненого рюкзака дронів
local SETTINGS_PROPERTY = "smartdrones_settings"
local PACKS = {
  smartdronepack = 1, smartdronepack2 = 2, smartdronepack3 = 3, smartdronepack4 = 4,
  smartcombatpack = 1, smartcombatpack2 = 2, smartcombatpack3 = 3, smartcombatpack4 = 4,
  smartcombopack = 1, smartcombopack2 = 2, smartcombopack3 = 3, smartcombopack4 = 4
}

local function extraSlots(level)
  local ok, c = pcall(root.assetJson, "/smartdrones.config")
  local t = ok and c and c.modules and c.modules.extraSlots or {}
  return tonumber(t[tostring(level)]) or (level - 1)
end

-- ефекти додаткових модулів (лише в межах слотів, які дає рівень рюкзака)
local function moduleEffects()
  local b = player.equippedItem("back")
  if not (b and PACKS[b.name]) then return {}, "" end
  local mods = (b.parameters and b.parameters.smartModules) or {}
  local effects, keyParts, seen = {}, {}, {}
  for i = 1, extraSlots(PACKS[b.name]) do
    local m = mods[tostring(i)]
    if type(m) == "table" and m.name then
      local aug = m.parameters and m.parameters.augment
      if not aug then
        local ok, c = pcall(root.itemConfig, m)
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
    return { pack = s.pack or {}, dock = s.dock or {}, modules = effects, modulesKey = key }
  end)
end
