-- Smart Drones: вікно сховища логістичної станції з перемикачем "заповнювати порожні скрині"
local function show(on)
  self.fill = on
  widget.setText("fillEmpty", on and "^green;Порожні: так" or "Порожні: ні")
end

function init()
  self.hub = pane.containerEntityId()
  self.fill = false
  widget.setText("fillEmpty", "Порожні: ...")
  self.promise = world.sendEntityMessage(self.hub, "smartDrone_getHubOptions")
end

-- фільтр руди (лише у вікні шахтарської станції: слоти f0..f3, фантомні — предмет не забирається)
local FILTER = 4
local function showFilter(list)
  self.filter = {}
  for i = 1, FILTER do
    local n = list and list[i]
    if type(n) ~= "string" or n == "" then n = nil end
    self.filter[i] = n
    pcall(widget.setItemSlotItem, "f" .. (i - 1), n and { name = n, count = 1 } or nil)
  end
end

function update(dt)
  if self.promise and self.promise:finished() then
    if self.promise:succeeded() then
      local r = self.promise:result()
      if type(r) == "table" then
        show(r.fillEmpty == true)
        showFilter(r.miningFilter)
      end
    end
    self.promise = nil
  end
end

function onFilter(name)
  local i = tonumber(name:match("%d+")) + 1
  local held = player.swapSlotItem()
  self.filter = self.filter or {}
  self.filter[i] = held and held.name or nil
  local list = {}
  for k = 1, FILTER do list[k] = self.filter[k] or "" end
  showFilter(list)
  local any = false
  for k = 1, FILTER do if self.filter[k] then any = true end end
  widget.setText("statusMessage", any and "^gray;Дрони добувають лише вибране" or "^gray;Фільтр порожній: добувають усе")
  self.promise = world.sendEntityMessage(self.hub, "smartDrone_setHubOptions", { miningFilter = list })
end

function onToggleFill()
  local want = not self.fill
  show(want)
  widget.setText("statusMessage", want and "^gray;Предмети без своєї скрині підуть у порожні скрині 'Куди'" or "^gray;Предмети без своєї скрині лишаються тут")
  self.promise = world.sendEntityMessage(self.hub, "smartDrone_setHubOptions", { fillEmpty = want })
end
