-- Smart Drones: спільний запуск "дому" для станцій і рюкзаків.
-- Базові параметри рівня - /smartdrones.config (tierKey).
-- Поверх них - налаштування персонажа з пульта (player property "smartdrones_settings").
require "/scripts/smartdrone/home.lua"
require "/scripts/smartdrone/settings.lua"
require "/scripts/smartdrone/logistics.lua"
require "/scripts/smartdrone/transport.lua"
require "/scripts/smartdrone/build.lua"

SmartDroneEntry = {}

local function log(fmt, ...)
  if sb and sb.logInfo then sb.logInfo("[SmartDrones] " .. fmt, ...) end
end

-- чи є робота для дронів цього типу біля станції
local function hostileNear(pos, radius)
  local ok, ids = pcall(world.monsterQuery, pos, radius)
  if not ok or not ids then return false end
  for _, id in ipairs(ids) do
    local okA, aggr = pcall(world.entityAggressive, id)
    if okA and aggr then
      local dead = false
      if world.entityHealth then
        local okH, hp = pcall(world.entityHealth, id)
        dead = okH and type(hp) == "table" and hp[1] and hp[1] <= 0
      end
      if not dead then return true end
    end
  end
  return false
end

local function stationHasWork(st)
  return function(ktype, kcfg, home)
    if ktype == "smartminingdrone" then return home:hasOreWork() end
    if ktype == "smartcombatdrone" then return hostileNear(st.getPos(), (kcfg or {}).workRadius or 30) end
    if ktype == "smartlogisticsdrone" then return st.logistics == nil or st.logistics:hasJob() end
    if ktype == "smartcargodrone" then return st.transport == nil or st.transport:hasJob() end
    return true
  end
end

local function buildHome(st, ignoreIds)
  local ov = st.overrides
  if st.idleHidden then
    ov = SmartDroneSettings.deepcopy(st.overrides or {})
    ov.hidden = true                 -- гравець давно не рухається: дрони сховані в рюкзак
  end
  local t = SmartDroneSettings.applyOverrides(st.base, ov, st.level, st.section)
  local kinds = SmartDroneSettings.kinds(t, st.defaultType)
  -- станції: + логістичні дрони (не залежать від "дронів на рівень")
  local lg = SmartDroneSettings.all().logistics
  if st.mode == "dock" and type(lg) == "table" and lg.enabled ~= false and (lg.count or 0) > 0 then
    table.insert(kinds, { type = "smartlogisticsdrone", count = lg.count, config = lg.drone or {} })
  end
  local scanCfg = kinds[1].config
  for _, k in ipairs(kinds) do
    if k.type == "smartminingdrone" then scanCfg = k.config break end
  end
  local h = SmartDroneHome.new({
    mode = st.mode,
    getPos = st.getPos,
    spawnPos = st.spawnPos,
    kinds = kinds,
    scanConfig = scanCfg,
    respawnTime = t.respawnTime or 5.0,
    tilesPerUpdate = t.tilesPerUpdate or 300,
    scanOre = SmartDroneSettings.hasMiners(kinds),
    ignoreIds = ignoreIds,
    hasWork = (st.mode == "dock") and stationHasWork(st) or nil,
    parkConfig = SmartDroneSettings.all().dockPark
  })
  if st.miningFilter then h:setOreFilter(st.miningFilter) end
  return h
end

function SmartDroneEntry.setOverrides(st, ov)
  if type(ov) ~= "table" then ov = {} end
  if SmartDroneSettings.same(ov, st.overrides) then return false end
  st.overrides = SmartDroneSettings.deepcopy(ov)
  if st.mode == "dock" and storage then storage.smartdroneSettings = st.overrides end
  local ignore = st.home and st.home:dismissAll() or nil
  st.home = buildHome(st, ignore)
  log("%s: settings applied (speed=%s radius=%s drill=%s perLevel=%s)", st.key,
    tostring(ov.flySpeed), tostring(ov.workRadius), tostring(ov.drillTime), tostring(ov.perLevel))
  return true
end

-- чий персонаж задає налаштування: рюкзак - свій гравець; станція - найближчий гравець поруч
local function settingsSource(st)
  if st.mode == "owner" then return entity.id() end
  if not world.playerQuery then return nil end
  local pos = st.getPos()
  local ok, ids = pcall(world.playerQuery, pos, st.pollRadius)
  if not ok or not ids then return nil end
  local best, bestD
  for _, id in ipairs(ids) do
    local p = world.entityPosition(id)
    if p then
      local d = world.distance(p, pos)
      d = d[1] * d[1] + d[2] * d[2]
      if not bestD or d < bestD then best, bestD = id, d end
    end
  end
  return best
end

local function newState(mode, defaultType, getPos, spawnPos)
  local key = config.getParameter("tierKey") or config.getParameter("objectName")
  local st = {
    mode = mode, key = key, defaultType = defaultType,
    base = SmartDroneSettings.tier(key),
    level = SmartDroneSettings.levelOf(key),
    section = (mode == "dock") and "dock" or "pack",
    selfLoadTimer = 0,
    getPos = getPos, spawnPos = spawnPos,
    pollTimer = 0, pollInterval = (mode == "dock") and 5 or 2, pollRadius = 100,
    overrides = {}
  }
  if mode == "dock" and storage and type(storage.smartdroneSettings) == "table" then
    st.overrides = SmartDroneSettings.deepcopy(storage.smartdroneSettings)
  end
  st.home = buildHome(st)
  if mode == "dock" then
    st.logistics = SmartDroneLogistics.new({
      dockId = entity.id(), getPos = st.getPos,
      cfg = SmartDroneSettings.all().logistics or {}
    })
    message.setHandler("smartDrone_requestJob", function(_, _, droneId)
      if not (st.home and st.home.drones[droneId]) then return nil end
      return st.logistics:requestJob()
    end)
    message.setHandler("smartDrone_returnItem", function(_, _, droneId, item)
      st.logistics:returnItem(item)
      return true
    end)
    -- перемикач "заповнювати порожні скрині" (вікно сховища будь-якої станції)
    local savedFill = config and config.getParameter and config.getParameter("fillEmpty")
    if storage and storage.fillEmpty ~= nil then savedFill = storage.fillEmpty end
    st.logistics.fillEmpty = savedFill and true or false
    -- фільтр переживає розбирання станції: він зберігається і в параметрах предмета
    -- (retainObjectParametersInItem у .object), тож нова станція з того предмета його підхоплює
    local saved = config and config.getParameter and config.getParameter("miningFilter")
    st.miningFilter = (storage and type(storage.miningFilter) == "table") and storage.miningFilter
      or (type(saved) == "table" and saved) or {}
    if st.home and st.home.setOreFilter then st.home:setOreFilter(st.miningFilter) end
    message.setHandler("smartDrone_getHubOptions", function()
      return { fillEmpty = st.logistics.fillEmpty, miningFilter = st.miningFilter }
    end)
    message.setHandler("smartDrone_setHubOptions", function(_, _, opts)
      if type(opts) ~= "table" then return false end
      if opts.fillEmpty ~= nil then
        st.logistics.fillEmpty = opts.fillEmpty and true or false
        if storage then storage.fillEmpty = st.logistics.fillEmpty end
        if object and object.setConfigParameter then pcall(object.setConfigParameter, "fillEmpty", st.logistics.fillEmpty) end
        st.logistics.noDest = {}      -- одразу переглянути предмети, яким раніше не було місця
      end
      -- фільтр руди шахтарської станції (фантомні слоти у вікні сховища)
      if type(opts.miningFilter) == "table" then
        local f = {}
        for i = 1, 8 do
          local n = opts.miningFilter[i]
          f[i] = (type(n) == "string" and n ~= "") and n or ""
        end
        st.miningFilter = f
        if storage then storage.miningFilter = f end
        if object and object.setConfigParameter then pcall(object.setConfigParameter, "miningFilter", f) end
        if st.home and st.home.setOreFilter then st.home:setOreFilter(f) end
      end
      return { fillEmpty = st.logistics.fillEmpty, miningFilter = st.miningFilter }
    end)
  end
  message.setHandler("smartDrone_applySettings", function(_, _, ov)
    SmartDroneEntry.setOverrides(st, ov)
    return true
  end)
  return st
end

function SmartDroneEntry.dock(defaultType)
  local p = entity.position()
  local dockPos = { p[1] + 0.5, p[2] + 1.5 }
  return newState("dock", defaultType,
    function() return dockPos end,
    function() return { dockPos[1], dockPos[2] + 2 } end)
end

-- логістична станція (хаб): вантажні дрони + сортувальники сховища
function SmartDroneEntry.hub()
  local p = entity.position()
  local hubPos = { p[1] + 0.5, p[2] + 1.5 }
  local st = newState("dock", "smartcargodrone",
    function() return hubPos end,
    function() return { hubPos[1], hubPos[2] + 2 } end)
  st.section = "hub"     -- пульт хабів не змінює
  local lg = SmartDroneSettings.all().logistics or {}
  st.transport = SmartDroneTransport.new({
    hubId = entity.id(), getPos = st.getPos,
    radius = (st.base.drone or {}).workRadius or 300,
    cfg = lg,
    destPositions = function()
      local out = {}
      for _, c in ipairs(st.logistics and st.logistics.chests or {}) do out[#out + 1] = c.pos end
      return out
    end
  })
  message.setHandler("smartDrone_requestTransport", function(_, _, droneId)
    if not (st.home and st.home.drones[droneId]) then return nil end
    return st.transport:requestJob(droneId)
  end)
  message.setHandler("smartDrone_sourceVisited", function(_, _, droneId, pos, took, gone)
    st.transport:visited(droneId, pos, took, gone)
    return true
  end)
  return st
end

function SmartDroneEntry.pack(defaultType)
  local st = newState("owner", defaultType,
    function() return mcontroller.position() end,
    function() local q = mcontroller.position(); return { q[1], q[2] + 3 } end)
  local prot = SmartDroneSettings.protections(st.base.protection)
  if #prot > 0 and effect and effect.addStatModifierGroup then
    local ok, gid = pcall(effect.addStatModifierGroup, prot)
    if ok then st.protectionGroup = gid end
  end
  return st
end

-- будівельний рюкзак: дрони будують фігуру із завдання (вікно 'Будівництво' в пульті)
function SmartDroneEntry.builderPack()
  local st = SmartDroneEntry.pack("smartbuilderdrone")
  st.build = SmartDroneBuild.new({
    getPos = st.getPos,
    getRadius = function()
      local t = SmartDroneSettings.applyOverrides(st.base, st.overrides, st.level, st.section)
      return (t.drone or {}).workRadius or 40
    end,
    droneCount = function()
      local n = 0
      for _ in pairs(st.home and st.home.drones or {}) do n = n + 1 end
      return n
    end,
    carriedBy = function(item)
      for _, list in pairs(st.carrying) do
        for _, c in pairs(type(list) == "table" and list or {}) do
          if c == item then return true end
        end
      end
      return false
    end
  })
  st.carrying = {}       -- що несе кожен дрон (з запитів)
  st.pollInterval = 1
  message.setHandler("smartDrone_buildRequest", function(_, _, droneId, pos, carried)
    if not (st.home and st.home.drones[droneId]) then return nil end
    for id in pairs(st.carrying) do
      if not st.home.drones[id] then st.carrying[id] = nil end
    end
    st.carrying[droneId] = carried
    return st.build:request(droneId, pos, carried)
  end)
  message.setHandler("smartDrone_buildReport", function(_, _, droneId, tile, result)
    st.build:report(droneId, tile, result)
    return true
  end)
  message.setHandler("smartDrone_buildStatus", function()
    return st.build:status()
  end)
  return st
end

-- ---- сон дронів рюкзака, коли гравець довго не рухається ----
local function idleConfig()
  local c = SmartDroneSettings.all().idle
  return type(c) == "table" and c or {}
end

local function setIdle(st, on)
  if (st.idle or false) == on then return end
  st.idle = on
  log("%s: idle %s", st.key, on and "on" or "off")
  if st.build then
    st.tequilaTimer = 0                       -- таргани: одразу сказати сісти / встати
  else
    st.idleHidden = on                        -- решта дронів ховається в рюкзак
    local ignore = st.home and st.home:dismissAll() or nil
    st.home = buildHome(st, ignore)
  end
end

function SmartDroneEntry.updateIdle(st, dt)
  local c = idleConfig()
  local minutes = st.idleMinutes
  if minutes == nil then minutes = c.minutes or 10 end
  local pos = mcontroller and mcontroller.position and mcontroller.position()
  if not pos then return end
  local moved = false
  if not st.idleAnchor then
    st.idleAnchor = pos
  else
    local d = world.distance(pos, st.idleAnchor)
    if d[1] * d[1] + d[2] * d[2] > (c.moveTolerance or 1.0) ^ 2 then moved = true end
  end
  if c.wakeOnDamage ~= false and status and status.resource then
    local ok, hp = pcall(status.resource, "health")
    if ok and type(hp) == "number" then
      if st.idleHp and hp < st.idleHp - 0.01 then moved = true end
      st.idleHp = hp
    end
  end
  if moved or minutes <= 0 then
    st.idleAnchor = pos
    st.idleTime = 0
    setIdle(st, false)
  else
    st.idleTime = (st.idleTime or 0) + dt
    local want = st.idleTime >= minutes * 60
    -- поки є що будувати, таргани працюють (якщо не сказано інакше)
    if want and st.build and not c.builderSleepWhileBuilding then
      local s = st.build:status()
      if s.active and (s.todo or 0) > 0 then want = false end
    end
    setIdle(st, want)
  end
  -- таргани: повторювати стан раз на секунду (нові таргани теж мають знати)
  if st.build and st.home then
    st.tequilaTimer = (st.tequilaTimer or 0) - dt
    if st.tequilaTimer <= 0 then
      st.tequilaTimer = 1.0
      -- кожен тарган отримує свій номер місця (сталий порядок), щоб не сідали один на одного
      local ids = {}
      for id in pairs(st.home.drones or {}) do ids[#ids + 1] = id end
      table.sort(ids)
      local seatCfg = { start = c.seatStart or 3, spacing = c.seatSpacing or 3 }
      for i, id in ipairs(ids) do
        world.sendEntityMessage(id, "smartDrone_tequila", st.idle and true or false, i, seatCfg)
      end
    end
  end
end

function SmartDroneEntry.update(st, dt)
  if not st.home then return end      -- уже зупинено (stop)
  if st.mode == "owner" then SmartDroneEntry.updateIdle(st, dt) end
  st.home:update(dt)
  if st.build then st.build:update(dt) end
  if st.logistics then st.logistics:update(dt) end
  if st.transport then st.transport:update(dt) end
  -- станції тримають свою ділянку завантаженою (працюють, поки ти на планеті)
  if st.mode == "dock" and world.loadRegion then
    local lg = SmartDroneSettings.all().logistics or {}
    if lg.keepStationsLoaded then
      st.selfLoadTimer = st.selfLoadTimer - dt
      if st.selfLoadTimer <= 0 then
        st.selfLoadTimer = 1.0
        local p = st.getPos()
        pcall(world.loadRegion, { p[1] - 16, p[2] - 16, p[1] + 16, p[2] + 16 })
      end
    end
  end
  if st.promise and st.promise:finished() then
    if st.promise:succeeded() then
      local r = st.promise:result()
      if type(r) == "table" then
        SmartDroneEntry.setOverrides(st, r[st.section])
        if st.mode == "owner" then SmartDroneEntry.applyModules(st, r.modules, r.modulesKey) end
        if st.build then st.build:setJob(r.build) end
        if st.mode == "owner" then st.idleMinutes = type(r.pack) == "table" and r.pack.idleMinutes or nil end
      end
    end
    st.promise = nil
  end
  st.pollTimer = st.pollTimer - dt
  if st.pollTimer <= 0 and not st.promise then
    st.pollTimer = st.pollInterval
    local pid = settingsSource(st)
    if pid then st.promise = world.sendEntityMessage(pid, "smartDrone_getSettings") end
  end
end

-- ефекти додаткових модулів рюкзака (модуль 1 - рідний слот, його вмикає сама гра)
local MODULES_CATEGORY = "smartdronemodules"
function SmartDroneEntry.applyModules(st, effects, key)
  key = key or ""
  if key == (st.modulesKey or "") then return end
  st.modulesKey = key
  if not (status and status.setPersistentEffects) then return end
  if type(effects) == "table" and #effects > 0 then
    pcall(status.setPersistentEffects, MODULES_CATEGORY, effects)
    log("%s: modules applied: %s", st.key, key)
  else
    pcall(status.clearPersistentEffects, MODULES_CATEGORY)
  end
end

-- broken = станцію розібрали (die): речі з дронів - гравцеві, що поруч
function SmartDroneEntry.stop(st, broken)
  if not st then return end
  if st.stopped then return end
  st.stopped = true
  -- ефекти модулів тут НЕ знімаємо: clearPersistentEffects під час uninit рюкзака змушує гру
  -- знову викликати uninit цього ж ефекту -> нескінченна рекурсія й падіння гри (лог 2026-12-20).
  -- Їх знімає скрипт гравця (playergive.lua), коли рюкзака дронів більше нема.
  st.modulesKey = nil
  if st.home then
    local pid = nil
    if broken and st.mode == "dock" then pid = settingsSource(st) end
    st.home:dismissAll(pid)
    st.home = nil
  end
  if st.protectionGroup and effect and effect.removeStatModifierGroup then
    pcall(effect.removeStatModifierGroup, st.protectionGroup)
    st.protectionGroup = nil
  end
end
