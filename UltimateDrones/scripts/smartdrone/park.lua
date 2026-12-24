-- Станції: дрон без роботи ховається в док. Дрон сам рахує, скільки він без діла біля станції,
-- і питає дім "можна сховатися?". Дім погоджується лише коли для дронів цього типу роботи нема.
SmartDronePark = SmartDronePark or {}

local function cfg()
  local ok, c = pcall(root.assetJson, "/smartdrones.config")
  local p = ok and type(c) == "table" and c.dockPark or nil
  return type(p) == "table" and p or {}
end

-- idle: дрон зараз нічим не зайнятий, порожній і біля станції. Повертає true - час зникнути.
function SmartDronePark.tick(s, dt, idle)
  if s.mode == "owner" then return false end           -- рюкзаки ховаються інакше (сон у пульті)
  if not idle then
    s.parkTime = 0
    return false
  end
  if s.parkPromise then
    if not s.parkPromise:finished() then return false end
    local yes = s.parkPromise:succeeded() and s.parkPromise:result() == true
    s.parkPromise = nil
    s.parkTime = 0
    return yes
  end
  if s.parkDelay == nil then
    local c = cfg()
    s.parkDelay = (c.enabled == false) and false or (c.delay or 5)
  end
  if not s.parkDelay then return false end
  s.parkTime = (s.parkTime or 0) + dt
  if s.parkTime >= s.parkDelay and s.homeId and world.entityExists(s.homeId) then
    s.parkPromise = world.sendEntityMessage(s.homeId, "smartDrone_park", entity.id())
  end
  return false
end

-- тихо зникнути (вантажу немає, рятувати нічого)
function SmartDronePark.vanish(s)
  s.dead = true
  pcall(status.setResource, "health", 0)
end
