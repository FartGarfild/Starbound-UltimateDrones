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

function update(dt)
  if self.promise and self.promise:finished() then
    if self.promise:succeeded() then
      local r = self.promise:result()
      if type(r) == "table" then show(r.fillEmpty == true) end
    end
    self.promise = nil
  end
end

function onToggleFill()
  local want = not self.fill
  show(want)
  widget.setText("statusMessage", want and "^gray;Предмети без своєї скрині підуть у порожні скрині «Куди»" or "^gray;Предмети без своєї скрині лишаються тут")
  self.promise = world.sendEntityMessage(self.hub, "smartDrone_setHubOptions", { fillEmpty = want })
end
