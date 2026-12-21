-- Smart Drones: пульт - відкриває вікно налаштувань дронів
function init()
  activeItem.setHoldingItem(true)
end

function update(dt, fireMode, shiftHeld)
end

function activate(fireMode, shiftHeld)
  activeItem.interact("ScriptPane", "/interface/scripted/smartdrones/remote.config")
  animator.playSound("open")
end
