-- Smart Drones: рюкзак дронів-будівельників (параметри — /smartdrones.config + пульт)
require "/scripts/smartdrone/entry.lua"

function init()
  self.st = SmartDroneEntry.builderPack()
end

function update(dt)
  SmartDroneEntry.update(self.st, dt)
end

function uninit()
  SmartDroneEntry.stop(self.st)
end
