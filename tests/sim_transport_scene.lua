-- ---- сцена: далека шахта (x=700) і склад біля дому (x=100) ----
local far = container("smartdronedock", { 700, 100 }, 16, {
  { "ironore", 300 }, { "copperore", 150 }, { "monsterdrop", 40 }, { "gem", 30 }, { "weirdthing", 5 }, { "fish", 9 }, { "seed", 12 } })
far.env = makeEnv(far, { tierKey = "smartdronedock", objectName = "smartdronedock" })
loadInto("/objects/smartdrone/smartdronedock.lua", far.env)
local srcMarker = newEntity({ kind = "object", name = "smartlogisticssource", pos = { 701.5, 100 } })
srcMarker.env = makeEnv(srcMarker, {})
loadInto("/objects/smartlogistics/smartlogisticssource.lua", srcMarker.env)

local FARLOCKER = container("shadowshiplocker", { 650, 100 }, 64, { { "gem", 10 }, { "ironore", 50 } })
FARLOCKER.spaces = {}
for dx = -2, 1 do for dy = -1, 2 do FARLOCKER.spaces[#FARLOCKER.spaces + 1] = { dx, dy } end end
local farLockerMarker = newEntity({ kind = "object", name = "smartlogisticssource", pos = { 653.5, 103 } })
farLockerMarker.env = makeEnv(farLockerMarker, {})
loadInto("/objects/smartlogistics/smartlogisticssource.lua", farLockerMarker.env)
-- один маркер «Звідки» на дві скрині
local S1 = container("woodenchest", { 598, 100 }, 4, { { "ironore", 20 } })
local S2 = container("woodenchest", { 602, 100 }, 4, { { "monsterdrop", 7 } })
local s12 = newEntity({ kind = "object", name = "smartlogisticssource", pos = { 600, 101 } })
s12.env = makeEnv(s12, {}); loadInto("/objects/smartlogistics/smartlogisticssource.lua", s12.env)
local hub = container("smartlogisticshub", { 100, 100 }, 16, {})
hub.env = makeEnv(hub, { tierKey = (SCENARIO == "hub4" or SCENARIO == "removeSource" or SCENARIO == "fill") and "smartlogisticshub4" or "smartlogisticshub", objectName = "smartlogisticshub" })
loadInto("/objects/smartlogistics/smartlogisticshub.lua", hub.env)
local A = container("woodenchest", { 110, 100 }, 4, { { "ironore", 1 } })   -- «Куди»: руда
local B = container("woodenchest", { 88, 100 }, 4, { { "leather", 1 } })    -- «Куди»: дроп
local G = container("woodenchest", { 104, 112 }, 2, { { "gem", 1 } })       -- «Куди»: самоцвіти
local LOOP = container("woodenchest", { 120, 100 }, 4, { { "copperore", 7 } })  -- і «Звідки», і «Куди»
local mk = function(name, x, y)
  local e = newEntity({ kind = "object", name = name, pos = { x, y } })
  if name == "smartlogisticssource" then e.env = makeEnv(e, {}); loadInto("/objects/smartlogistics/smartlogisticssource.lua", e.env) end
  return e
end
mk("smartlogisticsmarker", 111.5, 100); mk("smartlogisticsmarker", 89, 101); mk("smartlogisticsmarker", 105, 112)
mk("smartlogisticsmarker", 121.5, 100); local loopSrc = mk("smartlogisticssource", 119, 101)
-- три порожні скрині під одним маркером «Куди»
local E1 = container("woodenchest", { 78, 100 }, 4, {})
local E2 = container("woodenchest", { 80, 100 }, 4, {})
local E3 = container("woodenchest", { 82, 100 }, 4, {})
mk("smartlogisticsmarker", 80, 101.5)

local objs = { far, srcMarker, hub, loopSrc, farLockerMarker, s12 }
for _, o in ipairs(objs) do call(o, "init") end
if SCENARIO == "fill" then
  local r = hub.handlers.smartDrone_setHubOptions("x", false, { fillEmpty = true })
  FILL_REPLY = r and r.fillEmpty
end
local farUpdates, farUpdatesAfterLeave = 0, 0

local function stepAll(dt)
  TICK = TICK + 1; SIM_T = TICK / 60
  local keep = {}
  for _, m in ipairs(PENDING) do
    if TICK >= m.pr._at then
      local e = entities[m.id]; local h = e and e.handlers and e.handlers[m.name]
      if h then local prev = current; current = e; m.pr._res = h(m.name, false, table.unpack(m.args)); m.pr._ok = true; current = prev end
      m.pr._done = true
    else keep[#keep + 1] = m end
  end
  PENDING = keep
  if TICK % 10 == 0 then
    for _, o in ipairs(objs) do
      if entities[o.id] and isLoaded(o.pos) then
        call(o, "update", 10 / 60)
        if o == far then farUpdates = farUpdates + 1; if SIM_T > 12 then farUpdatesAfterLeave = farUpdatesAfterLeave + 1 end end
      end
    end
  end
  for _, d in ipairs(drones) do if entities[d.id] then
    call(d, "update", dt)
    local v = d.ctrl or { 0, 0 }; local mx = (d.force or 0) * dt
    for i = 1, 2 do local dv = v[i] - d.vel[i]; dv = math.max(-mx, math.min(mx, dv)); d.vel[i] = d.vel[i] + dv end
    d.pos[1] = d.pos[1] + d.vel[1] * dt; d.pos[2] = d.pos[2] + d.vel[2] * dt
    if d.env.shouldDie() then call(d, "die"); entities[d.id] = nil
    elseif not isLoaded(d.pos) then
      entities[d.id] = nil; UNLOADED_DRONES = UNLOADED_DRONES + 1
      if d.env.self.cargo then for _, it in ipairs(d.env.self.cargo) do LOST = (LOST or 0) + it.count end end
    end
  end end
end

for t = 1, SECONDS * 60 do
  if t == 60 * 5 then PLAYER_POS = { 100, 100 } end      -- гравець пішов додому
  if SCENARIO == "removeSource" and t == 60 * 60 then entities[srcMarker.id] = nil end  -- маркер зник (без die)
  if t == 60 * (SECONDS - 90) then CARGO_BEFORE = #drones end
  stepAll(1 / 60)
end
CARGO_LATE = #drones - (CARGO_BEFORE or 0)

local function contents(e)
  local out = {}
  if not e.cont then return out end
  for i = 0, e.cont.size - 1 do local s = e.cont.slots[i]; if s then out[s.name] = (out[s.name] or 0) + s.count end end
  return out
end
local function fmt(t) local k = {}; for n, c in pairs(t) do k[#k + 1] = n .. "=" .. c end; table.sort(k); return table.concat(k, " ") end
local R = { E1 = fmt(contents(E1)), E2 = fmt(contents(E2)), E3 = fmt(contents(E3)), fillReply = tostring(FILL_REPLY), hubStorageFill = tostring(hub.env.storage.fillEmpty), S1 = fmt(contents(S1)), S2 = fmt(contents(S2)), farLocker = fmt(contents(FARLOCKER)), far = fmt(contents(far)), hub = fmt(contents(hub)), A = fmt(contents(A)), B = fmt(contents(B)), G = fmt(contents(G)), LOOP = fmt(contents(LOOP)) }
local total = {}
local function addT(t) for n, c in pairs(t) do total[n] = (total[n] or 0) + c end end
for _, e in pairs(entities) do
  if e.cont then addT(contents(e)) end
  if e.kind == "itemdrop" then addT({ [e.item.name] = e.item.count }) end
  if e.kind == "monster" then
    for _, it in ipairs(e.env.self.cargo or {}) do addT({ [it.name] = it.count }) end
    if e.env.self.carried then addT({ [e.env.self.carried.name] = e.env.self.carried.count }) end
  end
end
R.total = fmt(total)
local kinds = {}
for _, d in ipairs(drones) do if entities[d.id] then kinds[d.mtype] = (kinds[d.mtype] or 0) + 1 end end
R.drones = fmt(kinds)
R.unloadedDrones = UNLOADED_DRONES
R.lost = LOST or 0
R.cargoLate = CARGO_LATE
R.farUpdatesAfterLeave = farUpdatesAfterLeave
local reg = {}; for k in pairs(PROPS.smartdrones_sources or {}) do reg[#reg + 1] = k end; table.sort(reg)
R.sourceRegistry = table.concat(reg, " ")
return R
