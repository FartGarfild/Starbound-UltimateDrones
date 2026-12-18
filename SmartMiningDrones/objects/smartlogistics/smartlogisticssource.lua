-- Smart Drones: маркер «Звідки» — реєструє себе як джерело для вантажних дронів хаба
require "/scripts/smartdrone/sources.lua"

function init()
  self.pos = entity.position()
  self.timer = 0
end

function update(dt)
  self.timer = self.timer - dt
  if self.timer <= 0 then
    self.timer = 10
    SmartDroneSources.register(self.pos)
  end
end

function die()
  SmartDroneSources.unregister(self.pos)
end
