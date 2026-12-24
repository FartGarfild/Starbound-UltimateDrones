-- Smart Drones: термінал складу. Вікно показує спільний вміст мережі станції;
-- сам термінал - маленька скриня-буфер: що в неї покласти (Shift+клік), те піде в мережу.
require "/scripts/smartdrone/terminal.lua"
require "/scripts/smartdrone/station.lua"

-- Станції крафта не мають губитися, коли термінал знімають: їх список дублюється в параметри об'єкта,
-- а retainObjectParametersInItem (.object) переносить ці параметри у знятий предмет і назад.
local function isCraft() return ((config and config.getParameter("bufferSlots")) or 0) > 0 end

local function log(fmt, ...)
  if sb and sb.logInfo then sb.logInfo("[SmartDrones] craft terminal " .. entity.id() .. ": " .. fmt, ...) end
end

local function saveStations()
  if not isCraft() then return end
  local all = {}
  for _, it in ipairs(storage.stations or {}) do all[#all + 1] = it end
  for _, o in pairs(self.handed or {}) do all[#all + 1] = o.item end     -- віддані, але ще не підтверджені
  if object and object.setConfigParameter then pcall(object.setConfigParameter, "stations", all) end
end

function init()
  self.handed, self.handedId = {}, 0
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
  -- станції крафт-термінала: список у сховищі об'єкта, без обмеження кількості
  if type(storage.stations) ~= "table" then
    local saved = isCraft() and config.getParameter("stations") or nil
    storage.stations = {}
    for _, it in ipairs(type(saved) == "table" and saved or {}) do table.insert(storage.stations, it) end
  end
  saveStations()
  if isCraft() then log("init, stations: %s", #storage.stations) end
  message.setHandler("smartTerm_stations", function()
    return storage.stations
  end)
  message.setHandler("smartTerm_addStation", function(_, _, item)
    if type(item) ~= "table" or not item.name then return false end
    table.insert(storage.stations, item)
    saveStations()
    log("station added: %s (total %s)", item.name, #storage.stations)
    return true
  end)
  message.setHandler("smartTerm_removeStation", function(_, _, index, name)
    local it = storage.stations[index]
    if not it or it.name ~= name then return nil end      -- список змінився — нічого не віддаємо
    table.remove(storage.stations, index)
    -- вікно має підтвердити, що гравець отримав станцію; інакше (вікно закрили) вона вернеться в список
    self.handedId = self.handedId + 1
    self.handed[self.handedId] = { item = it, t = self.t }
    saveStations()
    return { item = it, token = self.handedId }
  end)
  message.setHandler("smartTerm_stationTaken", function(_, _, token)
    if not self.handed[token] then return false end
    log("station taken: %s (left %s)", self.handed[token].item.name, #storage.stations)
    self.handed[token] = nil
    saveStations()
    return true
  end)
  -- крафт: забрати інгредієнти з мережі на times разів (менше, якщо стільки нема)
  message.setHandler("smartTerm_craft", function(_, _, inputs, times)
    if not ensure() then return { times = 0 } end
    times = math.floor(times or 1)
    local have = {}
    for _, it in ipairs(self.term:list()) do
      local plain = it.parameters == nil or next(it.parameters) == nil
      if plain then have[it.name] = (have[it.name] or 0) + it.count end
    end
    for _, inp in ipairs(inputs or {}) do
      times = math.min(times, math.floor((have[inp[1]] or 0) / inp[2]))
    end
    if times <= 0 then return { times = 0 } end
    local taken = {}
    for _, inp in ipairs(inputs or {}) do
      local need = inp[2] * times
      local got = self.term:take({ name = inp[1] }, need)
      if got then table.insert(taken, got) end
      if not got or got.count < need then
        -- хтось забрав раніше: повернути все взяте
        for _, g in ipairs(taken) do self.term:put(g) end
        return { times = 0 }
      end
    end
    return { times = times }
  end)
  -- багатоступеневий крафт: кроки по черзі (спершу проміжні, останній — те, що просив гравець).
  -- Проміжні результати кладуться в мережу; якщо крок не вдався — зупинка, зроблене лишається в скринях.
  -- step = { i = {{назва, кількість}...}, t = разів, o = назва результату, c = скільки за раз, p = параметри }
  message.setHandler("smartTerm_craftPlan", function(_, _, steps)
    if not ensure() or type(steps) ~= "table" or #steps == 0 then return { done = 0, failed = 1 } end
    for k, st in ipairs(steps) do
      local taken, okStep = {}, true
      for _, inp in ipairs(st.i or {}) do
        local need = inp[2] * st.t
        local got = self.term:take({ name = inp[1] }, need)
        if got then table.insert(taken, got) end
        if not got or got.count < need then okStep = false break end
      end
      if not okStep then
        for _, g in ipairs(taken) do self.term:put(g) end
        return { done = k - 1, failed = k }
      end
      if k < #steps then
        local out = { name = st.o, count = (st.c or 1) * st.t, parameters = st.p }
        local rest = self.term:put(out)
        if rest then world.spawnItem(rest, entity.position()) end
      end
    end
    local last = steps[#steps]
    return { done = #steps, times = last.t }
  end)
  -- інвентар гравця повний: гра кинула результат під ноги — підібрати й покласти в мережу
  message.setHandler("smartTerm_rescue", function(_, _, name, count, pos)
    if not ensure() or not world.itemDropQuery or not world.takeItemDrop then return 0 end
    local left = count or 0
    local ok, ids = pcall(world.itemDropQuery, pos, 6)
    if not ok or not ids then return 0 end
    local moved = 0
    for _, id in ipairs(ids) do
      if left <= 0 then break end
      local okN, n = pcall(world.entityName, id)
      if okN and n == name then
        local okT, it = pcall(world.takeItemDrop, id, entity.id())
        if okT and it then
          local rest = self.term:put(it)
          if rest then world.spawnItem(rest, pos) end
          local c = (it.count or 1) - (rest and rest.count or 0)
          moved = moved + c
          left = left - (it.count or 1)
        end
      end
    end
    return moved
  end)
end

-- старі версії тримали станції в слотах 7..22: станції звідти йдуть у список,
-- а все інше, що туди потрапило (Shift+клік), — у мережу, як із буфера
local function sweepHiddenSlots()
  local id = entity.id()
  local buffer = (config and config.getParameter("bufferSlots")) or 0
  if buffer <= 0 then return end
  local size = world.containerSize(id) or 0
  for slot = buffer, size - 1 do
    local it = world.containerItemAt(id, slot)
    if it then
      local taken = world.containerTakeAt(id, slot)
      if taken then
        if SmartStation.filter(taken) then
          table.insert(storage.stations, taken)
          saveStations()
        elseif self.ensure() then
          local left = self.term:put(taken)
          if left then world.containerPutItemsAt(id, left, slot) end
        else
          world.containerPutItemsAt(id, taken, slot)
        end
      end
    end
  end
end

function update(dt)
  self.t = self.t + dt
  for token, o in pairs(self.handed) do
    if self.t - o.t > 5 then
      self.handed[token] = nil
      table.insert(storage.stations, o.item)
      saveStations()
    end
  end
  self.sweepTimer = (self.sweepTimer or 0) - dt
  if self.sweepTimer <= 0 then
    self.sweepTimer = 1.0
    pcall(sweepHiddenSlots)
  end
  self.bufferTimer = self.bufferTimer - dt
  if self.bufferTimer > 0 then return end
  self.bufferTimer = (self.term.cfg.bufferInterval or 0.5)
  local id = entity.id()
  -- буфер — лише перші bufferSlots слотів (у крафт-термінала далі лежать станції)
  local size = (config and config.getParameter("bufferSlots")) or world.containerSize(id) or 0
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

-- Термінал зняли: станції їдуть у предметі. Якщо предмета не буде (знищено) або гра не зберегла
-- параметр - станції випадають на землю.
function die(smash)
  if not isCraft() then return end
  saveStations()
  local all = {}
  for _, it in ipairs(storage.stations or {}) do all[#all + 1] = it end
  for _, o in pairs(self.handed or {}) do all[#all + 1] = o.item end
  local saved = config.getParameter("stations")
  if smash ~= true and config.getParameter("retainObjectParametersInItem")
    and type(saved) == "table" and #saved == #all then
    log("picked up, stations kept in the item: %s", #all)
    return
  end
  log("destroyed, stations dropped: %s", #all)
  for _, it in ipairs(all) do world.spawnItem(it, entity.position()) end
  storage.stations, self.handed = {}, {}
  saveStations()
end
