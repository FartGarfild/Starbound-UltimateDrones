-- Smart Drones: дрон зникає з речами (станцію розібрали, дрон загинув, дім не відповідає) -
-- речі переносяться під ноги гравцеві, а не падають десь далеко на планеті.
-- Кому: гравець, що розібрав станцію -> власник рюкзака -> найближчий гравець (rescue.searchRadius).
-- Нікого нема (гравець уже покинув планету) - падають на місці, як раніше.
SmartDroneRescue = {}
local cfgCache

local function cfg()
  if cfgCache == nil then
    local ok, c = pcall(root.assetJson, "/smartdrones.config")
    cfgCache = (ok and type(c) == "table" and type(c.rescue) == "table") and c.rescue or {}
  end
  return cfgCache
end

local function isPlayer(id)
  if not (id and world.entityExists(id)) then return false end
  if world.entityType then
    local ok, t = pcall(world.entityType, id)
    if ok then return t == "player" end
  end
  return false
end

function SmartDroneRescue.where(prefer, homeId)
  local c = cfg()
  if c.toPlayer == false then return nil end
  for _, id in ipairs({ prefer or false, homeId or false }) do
    if id and isPlayer(id) then return world.entityPosition(id) end
  end
  if not world.playerQuery then return nil end
  local here = mcontroller.position()
  local ok, ids = pcall(world.playerQuery, here, c.searchRadius or 3000)
  if not ok or type(ids) ~= "table" then return nil end
  local best, bestD
  for _, id in ipairs(ids) do
    local p = world.entityPosition(id)
    if p then
      local d = world.distance(p, here)
      d = d[1] * d[1] + d[2] * d[2]
      if not bestD or d < bestD then best, bestD = p, d end
    end
  end
  return best
end

-- items: список предметів; повертає true, якщо віддано гравцю
function SmartDroneRescue.drop(items, prefer, homeId)
  if type(items) ~= "table" or #items == 0 then return false end
  local target = SmartDroneRescue.where(prefer, homeId)
  local pos = target or mcontroller.position()
  for _, it in ipairs(items) do
    if it and it.name and (it.count or 1) > 0 then world.spawnItem(it, pos) end
  end
  return target ~= nil
end
