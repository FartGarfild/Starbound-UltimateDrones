-- Smart Drones: малювання контуру будівництва (лінії з параметра lineList, відносно гравця)
function update()
  localAnimator.clearDrawables()
  local pos = activeItemAnimation.ownerPosition()
  for _, l in ipairs(animationConfig.animationParameter("lineList") or {}) do
    localAnimator.addDrawable({ line = l.line, width = l.width, color = l.color, position = pos, fullbright = true })
  end
end
