-- Smart Drones: геометрія об'єктів.
-- Відстань від точки до НАЙБЛИЖЧОГО тайла, який об'єкт займає (а не до його точки прив'язки).
-- Потрібно для великих об'єктів — корабельних шаф, широких скринь тощо.
SmartDroneObj = {}

function SmartDroneObj.distTo(id, p)
  local base = world.entityPosition(id)
  if not base then return math.huge end
  local best
  if world.objectSpaces then
    local ok, spaces = pcall(world.objectSpaces, id)
    if ok and type(spaces) == "table" then
      for _, sp in pairs(spaces) do
        local c = { base[1] + sp[1] + 0.5, base[2] + sp[2] + 0.5 }
        local d = world.distance(c, p)
        d = math.sqrt(d[1] * d[1] + d[2] * d[2])
        if not best or d < best then best = d end
      end
    end
  end
  if not best then
    local d = world.distance(base, p)
    best = math.sqrt(d[1] * d[1] + d[2] * d[2])
  end
  return best
end

-- найближчий до точки об'єкт, що проходить фільтр, у межах radius від його тайлів
function SmartDroneObj.nearest(p, radius, filter)
  local ok, near = pcall(world.objectQuery, p, radius + 8)
  if not ok or not near then return nil end
  local best, bestD
  for _, id in ipairs(near) do
    if filter(id) then
      local d = SmartDroneObj.distTo(id, p)
      if d <= radius + 0.75 and (not bestD or d < bestD) then best, bestD = id, d end
    end
  end
  return best
end

-- усі об'єкти, що проходять фільтр, у межах radius від їхніх тайлів; від найближчого
function SmartDroneObj.allNear(p, radius, filter)
  local ok, near = pcall(world.objectQuery, p, radius + 8)
  if not ok or not near then return {} end
  local out = {}
  for _, id in ipairs(near) do
    if filter(id) then
      local d = SmartDroneObj.distTo(id, p)
      if d <= radius + 0.75 then out[#out + 1] = { id = id, d = d } end
    end
  end
  table.sort(out, function(a, b) return a.d < b.d end)
  local ids = {}
  for i, x in ipairs(out) do ids[i] = x.id end
  return ids
end
