-- Smart Drones: де лежать додаткові модулі рюкзака.
-- Гра не зберегла параметр smartModules на самому рюкзаку (лог: "module slot 1 not saved"),
-- тому модулі зберігаються в персонажі (player property), окремо для кожного виду рюкзака
-- (шахтарський / бойовий / комбо / будівельний; рівень не важливий — апгрейд їх не губить).
SmartDroneModStore = {}
local PROPERTY = "smartdrones_modules"

local function copy(v)
  if type(v) ~= "table" then return v end
  local r = {}
  for k, x in pairs(v) do r[k] = copy(x) end
  return r
end

-- порожня таблиця parameters може стати JSON-масивом "[]" — такі не зберігаємо
function SmartDroneModStore.clean(item)
  if type(item) ~= "table" or type(item.name) ~= "string" then return nil end
  local out = { name = item.name, count = 1 }
  local p = item.parameters
  if type(p) == "table" and next(p) ~= nil and p[1] == nil then out.parameters = copy(p) end
  return out
end

function SmartDroneModStore.family(packName)
  return (packName or ""):gsub("%d+$", "")
end

local function all()
  local t = player.getProperty(PROPERTY)
  if type(t) ~= "table" then t = {} end
  return t
end

-- модулі рюкзака: { [1] = item|nil, [2] = ..., [3] = ... }
function SmartDroneModStore.get(back)
  local out = {}
  if not back then return out end
  local fam = SmartDroneModStore.family(back.name)
  local mine = all()[fam]
  if type(mine) ~= "table" then
    -- старі версії писали в параметри рюкзака: перенести в персонажа один раз
    local legacy = back.parameters and back.parameters.smartModules
    mine = {}
    if type(legacy) == "table" then
      for i = 1, 3 do
        local it = SmartDroneModStore.clean(legacy[tostring(i)] or legacy[i])
        if it then mine["s" .. i] = it end
      end
    end
    local t = all(); t[fam] = mine; player.setProperty(PROPERTY, t)
  end
  for i = 1, 3 do out[i] = SmartDroneModStore.clean(mine["s" .. i]) end
  return out
end

function SmartDroneModStore.set(back, i, item)
  if not back then return false end
  local fam = SmartDroneModStore.family(back.name)
  SmartDroneModStore.get(back)                 -- перенесення старих даних, якщо треба
  local t = all()
  local mine = type(t[fam]) == "table" and t[fam] or {}
  mine["s" .. i] = SmartDroneModStore.clean(item)
  t[fam] = mine
  player.setProperty(PROPERTY, t)
  local check = SmartDroneModStore.get(back)[i]
  return (check and check.name) == (item and item.name)
end
