-- Smart Drones: інструмент будівника - ставить два кути завдання й малює контур.
require "/scripts/smartdrone/buildshape.lua"
local PROPERTY = "smartdrones_build"

local function loadJob()
  local j = player.getProperty(PROPERTY)
  if type(j) ~= "table" then j = {} end
  return j
end

function init()
  activeItem.setHoldingItem(true)
  self.drawTimer = 0
end

local function tileAt(p) return { math.floor(p[1]), math.floor(p[2]) } end

function activate(fireMode, shiftHeld)
  if shiftHeld and fireMode == "primary" then
    activeItem.interact("ScriptPane", "/interface/scripted/smartdrones/build.config")
    return
  end
  local j = loadJob()
  local t = tileAt(activeItem.ownerAimPosition())
  if fireMode == "primary" then j.a = t else j.b = t end
  -- нові кути - нове завдання; будівництво зупиняється, поки не натиснеш 'Будувати'
  j.active = false
  j.id = nil
  player.setProperty(PROPERTY, j)
  animator.playSound("corner")
end

function update(dt, fireMode, shiftHeld)
  self.drawTimer = self.drawTimer - dt
  if self.drawTimer > 0 then return end
  self.drawTimer = 0.1
  local j = loadJob()
  local me = mcontroller.position()
  local lines = {}
  local function rel(p) return world.distance(p, me) end
  local function box(x0, y0, x1, y1, color, width)
    local c = { { x0, y0 }, { x1 + 1, y0 }, { x1 + 1, y1 + 1 }, { x0, y1 + 1 } }
    for i = 1, 4 do
      local p, q = c[i], c[i % 4 + 1]
      table.insert(lines, { line = { rel(p), rel(q) }, width = width or 1.5, color = color })
    end
  end
  local aim = tileAt(activeItem.ownerAimPosition())
  box(aim[1], aim[2], aim[1], aim[2], { 255, 255, 255, 140 }, 1)
  if j.a then box(j.a[1], j.a[2], j.a[1], j.a[2], { 90, 255, 120, 255 }, 2.5) end
  if j.b then box(j.b[1], j.b[2], j.b[1], j.b[2], { 255, 170, 60, 255 }, 2.5) end
  if j.a and j.b then
    local r = SmartBuildShape.rect(j.a, j.b)
    box(r.x0, r.y0, r.x1, r.y1, j.active and { 255, 200, 60, 200 } or { 120, 200, 255, 200 }, 1.5)
    local door = SmartBuildShape.doorTiles(j, r)
    for _, d in ipairs(door) do box(d[1], d[2], d[1], d[2], { 255, 90, 90, 200 }, 1) end
  end
  activeItem.setScriptedAnimationParameter("lineList", lines)
end
