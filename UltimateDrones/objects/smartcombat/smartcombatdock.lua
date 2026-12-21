-- Smart Drones: бойова станція (параметри - /smartdrones.config + пульт)
require "/scripts/smartdrone/entry.lua"

function init()
  self.st = SmartDroneEntry.dock("smartcombatdrone")
end

function update(dt)
  SmartDroneEntry.update(self.st, dt)
end

function die()
  SmartDroneEntry.stop(self.st, true)    -- розібрали: речі дронів - гравцеві
end

function uninit()
  SmartDroneEntry.stop(self.st)
end
