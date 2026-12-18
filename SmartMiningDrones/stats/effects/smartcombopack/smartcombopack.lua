-- Smart Drones: комбінований рюкзак (параметри — /smartdrones.config + пульт)
require "/scripts/smartdrone/entry.lua"

function init()
  self.st = SmartDroneEntry.pack("smartminingdrone")
end

function update(dt)
  SmartDroneEntry.update(self.st, dt)
end

function uninit()
  SmartDroneEntry.stop(self.st)
end
