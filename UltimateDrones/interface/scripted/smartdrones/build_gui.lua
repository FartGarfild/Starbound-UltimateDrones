-- Smart Drones: вікно 'Будівництво' - фігура, режим шарів, блоки, старт/стоп.
-- Завдання зберігається в персонажі (player property "smartdrones_build"),
-- рюкзак-будівельник читає його й віддає статус повідомленням "smartDrone_buildStatus".
require "/scripts/smartdrone/buildshape.lua"
local PROPERTY = "smartdrones_build"

local SHAPE_NAMES = { fill = "Solid (wall / floor)", frame = "Outline frame", room = "Room" }
local SHAPE_INFO = {
  fill = "^gray;Fills the whole rectangle. Height 1 - floor, width 1 - wall.",
  frame = "^gray;Only the outline of the rectangle.",
  room = "^gray;Walls, floor and ceiling + full background inside."
}
local LAYER_NAMES = { both = "Both layers", fg = "Foreground only", bg = "Background only" }

local function nextOf(list, v)
  for i, x in ipairs(list) do
    if x == v then return list[i % #list + 1] end
  end
  return list[1]
end

local function load()
  local j = player.getProperty(PROPERTY)
  if type(j) ~= "table" then j = {} end
  j.shape = j.shape or "room"
  j.layers = j.layers or "both"
  if j.door == nil then j.door = true end
  return j
end

local function itemName(name)
  if not name then return "" end
  local ok, c = pcall(root.itemConfig, name)
  local d = ok and c and c.config and c.config.shortdescription
  return d or name
end

local function isBlock(name)
  return SmartBuildShape.materialFor(name) ~= nil
end

local function save()
  player.setProperty(PROPERTY, self.job)
end

-- змінили налаштування під час будівництва - перепланувати (поставлене лишається)
local function touch()
  if self.job.active then
    self.job.id = (self.job.id or 0) + 1
  end
  save()
end

local function refresh()
  local j = self.job
  if j.a and j.b then
    local r = SmartBuildShape.rect(j.a, j.b)
    widget.setText("corners", string.format("Corner 1: %d, %d   Corner 2: %d, %d   ^#ffd24a;%d x %d",
      j.a[1], j.a[2], j.b[1], j.b[2], r.x1 - r.x0 + 1, r.y1 - r.y0 + 1))
  else
    widget.setText("corners", string.format("Corner 1: %s   Corner 2: %s",
      j.a and (j.a[1] .. ", " .. j.a[2]) or "^red;none^reset;",
      j.b and (j.b[1] .. ", " .. j.b[2]) or "^red;none^reset;"))
  end
  widget.setText("shape", SHAPE_NAMES[j.shape])
  widget.setText("shapeinfo", SHAPE_INFO[j.shape])
  widget.setText("layers", LAYER_NAMES[j.layers])
  widget.setText("door", j.shape == "room" and (j.door and "Yes (3 tiles, left)" or "No") or "-")
  widget.setItemSlotItem("slot_fg", j.fgItem and { name = j.fgItem, count = 1 } or nil)
  widget.setItemSlotItem("slot_bg", j.bgItem and { name = j.bgItem, count = 1 } or nil)
  widget.setText("name_fg", itemName(j.fgItem))
  widget.setText("name_bg", j.bgItem and itemName(j.bgItem) or (j.fgItem and "^gray;(same as front)" or ""))
  -- скільки блоків треба за планом (без урахування вже зайнятих тайлів)
  if j.a and j.b then
    local need = {}
    for _, t in ipairs(SmartBuildShape.tiles(j)) do need[t.item] = (need[t.item] or 0) + 1 end
    local parts = {}
    for item, n in pairs(need) do
      local have = player.hasCountOfItem({ name = item, count = 1 }) or 0
      parts[#parts + 1] = string.format("%s %d (have %s%d^reset;)", itemName(item), n, have >= n and "^green;" or "^red;", have)
    end
    table.sort(parts)
    widget.setText("need", #parts > 0 and ("Need (max): " .. table.concat(parts, ", ")) or "^gray;Pick a block for the layer")
  else
    widget.setText("need", "")
  end
end

local function showStatus(s)
  if not self.job.active then
    widget.setText("status", "^gray;Not building. Press 'Build'.")
    widget.setText("status2", "")
    return
  end
  if s == "nopack" then
    widget.setText("status", "^red;Wear a Cockroach Builder Backpack.")
    widget.setText("status2", "")
    return
  end
  if type(s) ~= "table" or not s.active then
    widget.setText("status", "^gray;Preparing the job...")
    widget.setText("status2", "")
    return
  end
  local left = s.todo or 0
  widget.setText("status", string.format("%sPlaced %d/%d, occupied %d, left %d",
    s.done and "^green;Done! ^reset;" or "", s.placed or 0, s.total or 0, s.skipped or 0, left))
  local extra = {}
  if s.missing and #s.missing > 0 then
    local names = {}
    for _, m in ipairs(s.missing) do names[#names + 1] = itemName(m) end
    extra[#extra + 1] = "^red;Missing: " .. table.concat(names, ", ") .. "^reset;"
  end
  if (s.far or 0) > 0 then
    extra[#extra + 1] = string.format("^orange;Too far: %d^reset;", s.far)
  end
  if (s.notblock or 0) > 0 then
    extra[#extra + 1] = string.format("^red;Not a block: %d^reset;", s.notblock)
  end
  if (s.failed or 0) > 0 then
    extra[#extra + 1] = string.format("^orange;Can't place: %d^reset;", s.failed)
  end
  widget.setText("status2", table.concat(extra, " | "))
end

function init()
  self.job = load()
  self.statusTimer = 0
  refresh()
  showStatus(nil)
end

function update(dt)
  -- кути могли змінитися інструментом, поки вікно відкрите
  local j = player.getProperty(PROPERTY)
  if type(j) == "table" then
    local function same(p, q) return (p == nil and q == nil) or (p and q and p[1] == q[1] and p[2] == q[2]) end
    if not same(j.a, self.job.a) or not same(j.b, self.job.b) or j.active ~= self.job.active then
      self.job.a, self.job.b, self.job.active, self.job.id = j.a, j.b, j.active, j.id
      refresh()
    end
  end
  if self.statusPromise and self.statusPromise:finished() then
    if self.statusPromise:succeeded() then showStatus(self.statusPromise:result())
    else showStatus("nopack") end
    self.statusPromise = nil
  end
  self.statusTimer = self.statusTimer - dt
  if self.statusTimer <= 0 and not self.statusPromise then
    self.statusTimer = 0.5
    if self.job.active then
      self.statusPromise = world.sendEntityMessage(player.id(), "smartDrone_buildStatus")
    else
      showStatus(nil)
    end
    refresh()
  end
end

function onShape()
  self.job.shape = nextOf(SmartBuildShape.SHAPES, self.job.shape)
  touch(); refresh()
end

function onLayers()
  self.job.layers = nextOf(SmartBuildShape.LAYERS, self.job.layers)
  touch(); refresh()
end

function onDoor()
  if self.job.shape ~= "room" then return end
  self.job.door = not self.job.door
  touch(); refresh()
end

local function setSlot(field)
  local held = player.swapSlotItem()
  if held and held.name then
    if isBlock(held.name) then
      self.job[field] = held.name
      touch()
    else
      widget.setText("status2", "^red;Drones can't place: " .. itemName(held.name))
      return
    end
  end
  refresh()
end
function onSlotFg() setSlot("fgItem") end
function onSlotBg() setSlot("bgItem") end
function onClearFg() self.job.fgItem = nil; touch(); refresh() end
function onClearBg() self.job.bgItem = nil; touch(); refresh() end

function onStart()
  local j = self.job
  if not (j.a and j.b) then
    widget.setText("status", "^red;Set two corners with the Builder's Tool first.")
    return
  end
  if #SmartBuildShape.tiles(j) == 0 then
    widget.setText("status", "^red;Nothing to build: pick a block for the layer.")
    return
  end
  j.active = true
  j.id = (j.id or 0) + 1
  save()
  self.statusTimer = 0
end

function onStop()
  self.job.active = false
  save()
  showStatus(nil)
end

function onClearCorners()
  self.job.a, self.job.b = nil, nil
  self.job.active = false
  save()
  refresh()
  showStatus(nil)
end

function close()
  pane.dismiss()
end
