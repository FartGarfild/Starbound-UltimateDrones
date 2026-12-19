-- Smart Drones: фігури будівництва (спільне для інструмента, вікна й рюкзака).
-- job: { a={x,y}, b={x,y}, shape="fill"|"frame"|"room", layers="both"|"fg"|"bg",
--        fgItem, bgItem, door=true|false }
SmartBuildShape = {}

SmartBuildShape.SHAPES = { "fill", "frame", "room" }
SmartBuildShape.LAYERS = { "both", "fg", "bg" }
SmartBuildShape.DOOR_HEIGHT = 3

function SmartBuildShape.rect(a, b)
  return {
    x0 = math.min(a[1], b[1]), x1 = math.max(a[1], b[1]),
    y0 = math.min(a[2], b[2]), y1 = math.max(a[2], b[2])
  }
end

-- прохід у лівій стіні кімнати: 3 тайли над підлогою (якщо кімната достатньо висока)
function SmartBuildShape.doorTiles(job, r)
  local out = {}
  if job.shape ~= "room" or not job.door then return out end
  r = r or SmartBuildShape.rect(job.a, job.b)
  for y = r.y0 + 1, math.min(r.y0 + SmartBuildShape.DOOR_HEIGHT, r.y1 - 1) do
    table.insert(out, { r.x0, y })
  end
  return out
end

-- список тайлів: задній план (знизу вгору), потім передній (знизу вгору)
function SmartBuildShape.tiles(job)
  local r = SmartBuildShape.rect(job.a, job.b)
  local shape = job.shape or "fill"
  local mode = job.layers or "both"
  local fgItem = job.fgItem
  local bgItem = job.bgItem or job.fgItem
  local door = {}
  for _, d in ipairs(SmartBuildShape.doorTiles(job, r)) do door[d[1] .. "," .. d[2]] = true end
  local function border(x, y) return x == r.x0 or x == r.x1 or y == r.y0 or y == r.y1 end
  local out = {}
  if (mode == "both" or mode == "bg") and bgItem then
    for y = r.y0, r.y1 do
      for x = r.x0, r.x1 do
        if shape ~= "frame" or border(x, y) then
          table.insert(out, { x = x, y = y, layer = "background", item = bgItem })
        end
      end
    end
  end
  if (mode == "both" or mode == "fg") and fgItem then
    for y = r.y0, r.y1 do
      for x = r.x0, r.x1 do
        local want
        if shape == "fill" then want = true
        else want = border(x, y) and not door[x .. "," .. y] end
        if want then table.insert(out, { x = x, y = y, layer = "foreground", item = fgItem }) end
      end
    end
  end
  return out
end

-- назва матеріалу для предмета-блока (перевіряється за materialId, тож хибних збігів нема)
local matCache = {}
local exceptions = nil
function SmartBuildShape.materialFor(item)
  if type(item) ~= "string" then return nil end
  local c = matCache[item]
  if c ~= nil then return c or nil end
  local okI, ic = pcall(root.itemConfig, item)
  local mid = okI and ic and ic.config and ic.config.materialId
  local found = false
  if mid then
    if exceptions == nil then
      local ok, e = pcall(root.assetJson, "/smartdrones_materials.config")
      exceptions = (ok and type(e) == "table") and e or {}
    end
    local cands = {}
    if exceptions[item] then cands[#cands + 1] = exceptions[item] end
    cands[#cands + 1] = item
    for _, suf in ipairs({ "material", "mat", "block" }) do
      if item:sub(-#suf) == suf and #item > #suf then cands[#cands + 1] = item:sub(1, -#suf - 1) end
    end
    cands[#cands + 1] = item .. "s"
    for _, cand in ipairs(cands) do
      local okM, mc = pcall(root.materialConfig, cand)
      if okM and type(mc) == "table" and mc.config and mc.config.materialId == mid then found = cand break end
    end
  end
  matCache[item] = found
  return found or nil
end
