-- Smart Drones: вікно «Станції» крафт-термінала. Станції лежать у самому терміналі (без обмеження).
-- Клік зі станцією на курсорі — додати; порожнім курсором по станції — забрати назад.
require "/scripts/smartdrone/station.lua"
local PER_PAGE = 45

local function status(s) widget.setText("status", s or "") end

local function draw()
  local list = self.list or {}
  local pages = math.max(1, math.ceil(#list / PER_PAGE))
  if self.page > pages then self.page = pages end
  if self.page < 1 then self.page = 1 end
  widget.setText("page", self.page .. "/" .. pages)
  local base = (self.page - 1) * PER_PAGE
  for i = 0, PER_PAGE - 1 do
    local it = list[base + i + 1]
    widget.setItemSlotItem("s" .. i, it)
  end
  local groups, n = {}, 0
  for _, it in ipairs(list) do
    local f = SmartStation.filter(it)
    if f then for _, g in ipairs(f.filter) do if not groups[g] then groups[g] = true; n = n + 1 end end end
  end
  widget.setText("count", string.format("Stations: %d  ^gray;(recipe groups: %d)", #list, n))
end

local function refresh()
  if self.listPromise then return end
  self.listPromise = world.sendEntityMessage(self.term, "smartTerm_stations")
end

function init()
  self.term = pane.sourceEntity()
  self.page = 1
  self.list = {}
  self.timer = 0
  refresh()
  draw()
end

function update(dt)
  if self.listPromise and self.listPromise:finished() then
    local r = self.listPromise:succeeded() and self.listPromise:result() or nil
    self.listPromise = nil
    if type(r) == "table" then self.list = r; draw() end
  end
  local p = self.pending
  if p and p.promise:finished() then
    self.pending = nil
    local ok = p.promise:succeeded()
    local r = ok and p.promise:result() or nil
    if p.kind == "add" then
      if r == true then
        status("^green;Added: " .. (SmartStation.filter(p.item) or {}).label)
      else
        -- не додалося: повернути предмет
        if not player.swapSlotItem() then player.setSwapSlotItem(p.item) else player.giveItem(p.item) end
        status("^red;Could not add it")
      end
    elseif p.kind == "remove" then
      if type(r) == "table" and r.item then
        if not player.swapSlotItem() then player.setSwapSlotItem(r.item) else player.giveItem(r.item) end
        world.sendEntityMessage(self.term, "smartTerm_stationTaken", r.token)
        status("")
      else
        status("^orange;The list has changed, try again")
      end
    end
    refresh()
  end
  self.timer = self.timer - dt
  if self.timer <= 0 then self.timer = 1.0; refresh() end
end

function onSlot(name)
  if self.pending then return end
  local held = player.swapSlotItem()
  if held then
    if not SmartStation.filter(held) then status("^red;Not a crafting station") return end
    player.setSwapSlotItem(nil)
    self.pending = { kind = "add", item = held, promise = world.sendEntityMessage(self.term, "smartTerm_addStation", held) }
    return
  end
  local i = tonumber(name:match("%d+"))
  local index = (self.page - 1) * PER_PAGE + i + 1
  local it = (self.list or {})[index]
  if not it then return end
  self.pending = { kind = "remove", promise = world.sendEntityMessage(self.term, "smartTerm_removeStation", index, it.name) }
end

function onPrev() self.page = self.page - 1; draw() end
function onNext() self.page = self.page + 1; draw() end
function close() pane.dismiss() end
