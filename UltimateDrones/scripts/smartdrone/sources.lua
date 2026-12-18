-- Smart Drones: реєстр точок «Звідки» у властивості світу.
-- Маркер записує себе, коли завантажений, і видаляє, коли його ламають.
-- Так хаб знає про далекі джерела, навіть коли їхня ділянка вивантажена.
SmartDroneSources = {}
local PROP = "smartdrones_sources"

local function key(pos) return math.floor(pos[1]) .. "," .. math.floor(pos[2]) end

function SmartDroneSources.all()
  local ok, list = pcall(world.getProperty, PROP)
  if ok and type(list) == "table" then return list end
  return {}
end

function SmartDroneSources.register(pos)
  local list = SmartDroneSources.all()
  local k = key(pos)
  if not list[k] then
    list[k] = { pos[1], pos[2] }
    pcall(world.setProperty, PROP, list)
  end
end

function SmartDroneSources.unregister(pos)
  local list = SmartDroneSources.all()
  local k = key(pos)
  if list[k] then
    list[k] = nil
    pcall(world.setProperty, PROP, list)
  end
end
