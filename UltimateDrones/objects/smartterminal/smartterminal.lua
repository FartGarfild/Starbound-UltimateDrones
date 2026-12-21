-- Smart Drones: термінал складу. Вікно показує спільний вміст мережі станції;
-- сам термінал — маленька скриня-буфер: що в неї покласти (Shift+клік), те піде в мережу.
require "/scripts/smartdrone/terminal.lua"

function init()
  self.term = SmartDroneTerminal.new({ getPos = entity.position, selfId = entity.id() })
  self.bufferTimer = 0
  self.refreshAt = -1
  self.t = 0
  local function ensure()
    if self.t - self.refreshAt > 1 or not self.term.hub then
      self.term:refresh()
      self.refreshAt = self.t
    end
    return self.term.hub ~= nil
  end
  self.ensure = ensure
  message.setHandler("smartTerm_list", function()
    self.term:refresh(); self.refreshAt = self.t
    if not self.term.hub then return { hub = nil } end
    return { hub = self.term:hubName(), containers = #self.term.containers, items = self.term:list() }
  end)
  message.setHandler("smartTerm_take", function(_, _, item, count)
    if not ensure() then return nil end
    return self.term:take(item, count)
  end)
  message.setHandler("smartTerm_put", function(_, _, item)
    if not ensure() then return item end
    return self.term:put(item)
  end)
  -- кілька стаків за раз; повертає те, що не вмістилось
  message.setHandler("smartTerm_putMany", function(_, _, items)
    local left = {}
    if not ensure() then return items end
    for _, it in ipairs(items or {}) do
      local l = self.term:put(it)
      if l then table.insert(left, l) end
    end
    return left
  end)
end

function update(dt)
  self.t = self.t + dt
  self.bufferTimer = self.bufferTimer - dt
  if self.bufferTimer > 0 then return end
  self.bufferTimer = (self.term.cfg.bufferInterval or 0.5)
  local id = entity.id()
  local size = world.containerSize(id) or 0
  local any = false
  for slot = 0, size - 1 do
    if world.containerItemAt(id, slot) then any = true break end
  end
  if not any or not self.ensure() then return end
  for slot = 0, size - 1 do
    local it = world.containerItemAt(id, slot)
    if it then
      local taken = world.containerTakeAt(id, slot)
      if taken then
        local left = self.term:put(taken)
        if left then world.containerPutItemsAt(id, left, slot) end
      end
    end
  end
end
