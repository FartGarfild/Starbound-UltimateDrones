-- Smart Drones: вкладка крафту термінала.
-- Станції кладуться в слоти термінала (предмети-станції), рецепти — зі списку, який робить
-- make_recipe_index.py (/smartdrones_recipes.json). Інгредієнти беруться з мережі станції,
-- пікселі — з гравця. Результат — в інвентар; якщо там нема місця — у мережу.
CraftUI = {}
local CRAFT_SORTS = { "ready", "name" }
local CRAFT_SORT_NAMES = { ready = "Доступні", name = "Назва" }
local INGR = 8
local STATION_SLOTS = 16

local function copy(v)
  if type(v) ~= "table" then return v end
  local r = {}
  for k, x in pairs(v) do r[k] = copy(x) end
  return r
end

local function loadIndex()
  local ok, idx = pcall(root.assetJson, "/smartdrones_recipes.json")
  if not ok or type(idx) ~= "table" or type(idx.recipes) ~= "table" then return nil end
  local byGroup, byOutput = {}, {}
  for _, r in ipairs(idx.recipes) do
    byOutput[r.o] = byOutput[r.o] or {}
    table.insert(byOutput[r.o], r)
    for _, g in ipairs(r.g or {}) do
      byGroup[g] = byGroup[g] or {}
      table.insert(byGroup[g], r)
    end
  end
  return { recipes = idx.recipes, byGroup = byGroup, byOutput = byOutput }
end

-- фільтр крафту станції з її предмета (враховує рівень апгрейду, як у ванілі й FU)
function CraftUI.stationFilter(item)
  local ok, ic = pcall(root.itemConfig, item)
  local cfg = ok and ic and ic.config
  if type(cfg) ~= "table" then return nil end
  local params = item.parameters or {}
  local data = cfg.interactData
  if type(cfg.upgradeStages) == "table" and #cfg.upgradeStages > 0 then
    local stage = params.startingUpgradeStage or cfg.startingUpgradeStage or 1
    local st = cfg.upgradeStages[stage] or cfg.upgradeStages[1]
    data = (st and st.interactData) or data
  end
  if type(data) == "string" then
    local okA, a = pcall(root.assetJson, data)
    data = okA and a or nil
  end
  if type(data) ~= "table" then return nil end
  local filter = data.filter
  local requires = data.requiresBlueprint
  if type(data.config) == "string" then
    local okA, a = pcall(root.assetJson, data.config)
    if okA and type(a) == "table" then
      filter = filter or a.filter
      if requires == nil then requires = a.requiresBlueprint end
    end
  end
  if type(filter) ~= "table" or #filter == 0 then return nil end
  return { filter = filter, requiresBlueprint = requires ~= false,
    label = tostring(cfg.shortdescription or item.name):gsub("%^[^;]*;", "") }
end

function CraftUI.init()
  self.index = loadIndex()
  self.craftSort = "ready"
  self.selected = nil
  self.stationKey = nil
  self.known = {}
  self.groups = {}
  widget.setText("modeBtn", "Крафт")
  CraftUI.showMode()
end

function CraftUI.showMode()
  local craft = self.mode == "craft"
  for _, w in ipairs({ "itemGrid2", "stLbl", "selName", "x1", "x10", "xmax", "money", "planLbl" }) do widget.setVisible(w, craft) end
  for i = 0, INGR - 1 do widget.setVisible("g" .. i, craft); widget.setVisible("gc" .. i, craft) end
  for _, w in ipairs({ "itemGrid", "bufLbl", "help", "dump" }) do widget.setVisible(w, not craft) end
  widget.setText("modeBtn", craft and "Склад" or "Крафт")
end

-- які групи рецептів дають станції в слотах (+ ручний крафт "plain")
local function refreshStations()
  -- слоти станцій = слоти 7..22 контейнера термінала (читаємо напряму, як у вікнах FU;
  -- widget.itemGridItems у грі повертав лише перший предмет)
  local items = {}
  local term = pane.containerEntityId()
  for i = 1, STATION_SLOTS do
    local ok, it = pcall(world.containerItemAt, term, 6 + i)
    items[i] = (ok and type(it) == "table" and it.name) and it or nil
  end
  local key = {}
  for i = 1, STATION_SLOTS do
    local it = items[i]
    key[#key + 1] = it and (it.name .. (it.parameters and it.parameters.startingUpgradeStage or "")) or "-"
  end
  key = table.concat(key, ",")
  if key == self.stationKey then return end
  self.stationKey = key
  local groups = { plain = { requiresBlueprint = true } }
  local names, bad = {}, 0
  for i = 1, STATION_SLOTS do
    local it = items[i]
    if it then
      local f = CraftUI.stationFilter(it)
      if f then
        names[#names + 1] = f.label
        for _, g in ipairs(f.filter) do
          local e = groups[g] or { requiresBlueprint = true }
          if not f.requiresBlueprint then e.requiresBlueprint = false end
          groups[g] = e
        end
      else
        bad = bad + 1
      end
    end
  end
  self.groups = groups
  self.badStations = bad
  self.page = 1
end

local function known(name)
  local k = self.known[name]
  if k == nil then
    local ok, r = pcall(player.blueprintKnown, { name = name, count = 1 })
    k = ok and r and true or false
    self.known[name] = k
  end
  return k
end

local function haveMap()
  local m, sig = {}, {}
  for _, it in ipairs(self.items or {}) do
    if it.parameters == nil or next(it.parameters) == nil then
      m[it.name] = (m[it.name] or 0) + it.count
      sig[#sig + 1] = it.name .. it.count
    end
  end
  self.haveSig = table.concat(sig, ",")
  return m
end

local function times(r, have)
  local t = math.huge
  for _, inp in ipairs(r.i or {}) do t = math.min(t, math.floor((have[inp[1]] or 0) / inp[2])) end
  for cur, amt in pairs(r.m or {}) do
    local ok, n = pcall(player.currency, cur)
    t = math.min(t, math.floor(((ok and n) or 0) / amt))
  end
  if t == math.huge then t = 999 end
  return t
end

-- чи можна зробити рецепт на станціях у слотах (і чи відоме креслення)
local function usable(r)
  local need = true
  local any = false
  for _, g in ipairs(r.g or {}) do
    local e = self.groups[g]
    if e then
      any = true
      if not e.requiresBlueprint then need = false end
    end
  end
  if not any then return false end
  return (not need) or known(r.o)
end

-- ---- багатоступеневий крафт ----
-- План: що скрафтити проміжно (знизу вгору), щоб зробити times разів рецепт top.
-- stock — віртуальний залишок мережі (спільні інгредієнти рахуються один раз),
-- цикли відсікаються, глибина обмежена MAX_DEPTH. Повертає steps (у порядку виконання) і missing.
local MAX_DEPTH = 6

local function snapshot(st)
  local c = {}
  for k, v in pairs(st.stock) do c[k] = v end
  local m = {}
  for k, v in pairs(st.money) do m[k] = v end
  return { stock = c, money = m, n = #st.steps }
end
local function restore(st, s)
  st.stock, st.money = s.stock, s.money
  for i = #st.steps, s.n + 1, -1 do st.steps[i] = nil end
end

local need
-- зробити рецепт r times разів (інгредієнти — із залишку або проміжним крафтом)
local function doRecipe(st, r, times, depth, explain)
  for _, inp in ipairs(r.i or {}) do
    if not need(st, inp[1], inp[2] * times, depth + 1, explain) and not explain then return false end
  end
  for cur, amt in pairs(r.m or {}) do
    local have = st.money[cur] or 0
    if have < amt * times then
      if not explain then return false end
      st.missing[cur == "money" and "pixels" or cur] = (st.missing[cur == "money" and "pixels" or cur] or 0) + amt * times - have
      st.money[cur] = 0
    else
      st.money[cur] = have - amt * times
    end
  end
  table.insert(st.steps, { r = r, t = times })
  return true
end

local BUDGET = 4000     -- скільки кроків пошуку можна на один план (захист від вибуху варіантів)
need = function(st, name, qty, depth, explain)
  st.work = (st.work or 0) + 1
  if st.work > BUDGET then
    if explain then st.missing[name] = (st.missing[name] or 0) + qty end
    return false
  end
  local have = st.stock[name] or 0
  local use = math.min(have, qty)
  st.stock[name] = have - use
  qty = qty - use
  if qty <= 0 then return true end
  local cands = {}
  if depth <= MAX_DEPTH and not st.visiting[name] then
    for _, r in ipairs(self.index.byOutput[name] or {}) do
      if usable(r) then cands[#cands + 1] = r end
    end
  end
  st.visiting[name] = true
  for _, r in ipairs(cands) do
    local times = math.ceil(qty / (r.c or 1))
    local snap = snapshot(st)
    if doRecipe(st, r, times, depth, false) then
      st.stock[name] = (st.stock[name] or 0) + times * (r.c or 1) - qty    -- надлишок лишається в мережі
      st.visiting[name] = nil
      return true
    end
    restore(st, snap)
  end
  st.visiting[name] = nil
  if explain then
    -- пояснення: чого саме бракує (за першим рецептом, або сам предмет, якщо рецепта нема)
    if cands[1] and not st.explained[name] then
      st.explained[name] = true
      st.visiting[name] = true
      local times = math.ceil(qty / (cands[1].c or 1))
      doRecipe(st, cands[1], times, depth, true)
      st.visiting[name] = nil
      st.stock[name] = (st.stock[name] or 0) + times * (cands[1].c or 1) - qty
    else
      st.missing[name] = (st.missing[name] or 0) + qty
    end
  end
  return false
end

local function moneyNow()
  local m = {}
  for _, cur in ipairs({ "money" }) do
    local ok, n = pcall(player.currency, cur)
    m[cur] = (ok and n) or 0
  end
  return m
end

function CraftUI.plan(r, times, explain)
  local st = { stock = {}, money = moneyNow(), steps = {}, missing = {}, visiting = {}, explained = {} }
  for k, v in pairs(self.have or {}) do st.stock[k] = v end
  st.visiting[r.o] = true
  local ok = doRecipe(st, r, times, 0, explain)
  if explain then
    ok = next(st.missing) == nil
  end
  return ok, st.steps, st.missing
end

-- найбільше разів (до want), для яких є план
local function maxPlan(r, want)
  local ok = CraftUI.plan(r, 1, false)
  if not ok then return 0 end
  local lo, hi = 1, want
  while lo < hi do
    local mid = math.floor((lo + hi + 1) / 2)
    if CraftUI.plan(r, mid, false) then lo = mid else hi = mid - 1 end
  end
  return lo
end

local function planText(steps)
  local parts = {}
  local shown = math.min(#steps - 1, 4)
  for i = 1, shown do
    local s = steps[i]
    parts[#parts + 1] = string.format("%s x%d", Term.info(s.r.o).label, (s.r.c or 1) * s.t)
  end
  local s = table.concat(parts, ", ")
  if #steps - 1 > shown then s = s .. string.format(" і ще %d", #steps - 1 - shown) end
  return s
end

local function recipeList()
  local out, seen = {}, {}
  if not self.index then return out end
  local have = haveMap()
  self.have = have
  local q = Term.lower(self.query or "")
  for g, e in pairs(self.groups or {}) do
    for _, r in ipairs(self.index.byGroup[g] or {}) do
      if not seen[r] then
        seen[r] = true
        if usable(r) then
          local inf = Term.info(r.o)
          local cat = self.cat or "all"
          if (cat == "all" or inf.bucket == cat)
            and (q == "" or Term.lower(inf.label):find(q, 1, true) or Term.lower(r.o):find(q, 1, true)) then
            out[#out + 1] = { r = r, n = times(r, have), label = inf.label }
          end
        end
      end
    end
  end
  table.sort(out, function(a, b)
    if self.craftSort == "ready" and (a.n > 0) ~= (b.n > 0) then return a.n > 0 end
    if a.label ~= b.label then return Term.lower(a.label) < Term.lower(b.label) end
    return a.r.o < b.r.o
  end)
  return out
end

local function drawSelected()
  local s = self.selected
  for i = 0, INGR - 1 do
    widget.setItemSlotItem("g" .. i, nil)
    widget.setText("gc" .. i, "")
  end
  widget.setText("planLbl", "")
  widget.setText("money", "")
  if not s then
    widget.setText("selName", "^gray;Вибери рецепт у списку")
    return
  end
  local r = s.r
  local have = self.have or {}
  local direct = times(r, have)
  -- план перераховується лише коли змінився вміст мережі, станції або вибір (план може бути дорогим)
  local key = tostring(r) .. "|" .. tostring(self.haveSig) .. "|" .. tostring(self.stationKey)
  if not self.selPlan or self.selPlan.key ~= key then
    local ok0, steps0, missing0 = CraftUI.plan(r, 1, true)
    self.selPlan = { key = key, ok = ok0, steps = steps0, missing = missing0 }
  end
  local ok, steps, missing = self.selPlan.ok, self.selPlan.steps, self.selPlan.missing
  widget.setText("selName", string.format("%s x%d  ^gray;(одразу: %d)", Term.info(r.o).label, r.c or 1, direct))
  for i, inp in ipairs(r.i or {}) do
    if i > INGR then break end
    local h = have[inp[1]] or 0
    -- зелений — є; помаранчевий — буде скрафтовано з того, що є; червоний — бракує
    local col = h >= inp[2] and "^green;" or ((ok or not missing[inp[1]]) and "^orange;" or "^red;")
    widget.setItemSlotItem("g" .. (i - 1), { name = inp[1], count = 1 })
    widget.setText("gc" .. (i - 1), string.format("%s%s/%d", col, Term.fmt(h), inp[2]))
  end
  if ok and #steps > 1 then
    widget.setText("planLbl", "^orange;Спершу: " .. planText(steps))
  elseif not ok then
    local m = {}
    for name, n in pairs(missing) do
      m[#m + 1] = string.format("%s %d", name == "pixels" and "пікс." or Term.info(name).label, n)
    end
    table.sort(m)
    widget.setText("planLbl", "^red;Бракує: " .. table.concat(m, ", "))
  else
    widget.setText("planLbl", "")
  end
  local m = {}
  for cur, amt in pairs(r.m or {}) do
    local ok, n = pcall(player.currency, cur)
    m[#m + 1] = string.format("%s%d^reset; %s", ((ok and n) or 0) >= amt and "^green;" or "^red;", amt, cur == "money" and "пікс." or cur)
  end
  widget.setText("money", table.concat(m, " "))
end

function CraftUI.draw()
  refreshStations()
  local list = recipeList()
  self.shown = list
  local per = Term.PER_PAGE
  local pages = math.max(1, math.ceil(#list / per))
  if self.page > pages then self.page = pages end
  if self.page < 1 then self.page = 1 end
  widget.setText("page", self.page .. "/" .. pages)
  widget.setText("sort", CRAFT_SORT_NAMES[self.craftSort])
  local base = (self.page - 1) * per
  for i = 0, per - 1 do
    local e = list[base + i + 1]
    widget.setItemSlotItem("i" .. i, e and { name = e.r.o, count = 1, parameters = e.r.p } or nil)
    widget.setText("c" .. i, e and (e.n > 0 and ("^green;" .. Term.fmt(e.n)) or "^gray;0") or "")
  end
  -- оновити вибраний рецепт (кількості змінюються)
  if self.selected then
    for _, e in ipairs(list) do if e.r == self.selected.r then self.selected = e break end end
  end
  drawSelected()
  if not self.index then
    Term.status("^orange;Нема списку рецептів: запусти make_recipe_index.py (див. README)")
  elseif (self.badStations or 0) > 0 then
    Term.status("^orange;Не станція в слоті: " .. self.badStations)
  end
end

function CraftUI.update(dt)
  if self.mode ~= "craft" then return end
  -- станції могли покласти/забрати мишею: перевірити
  local before = self.stationKey
  refreshStations()
  if self.stationKey ~= before then CraftUI.draw() end
end

function CraftUI.onItem(name)
  local i = tonumber(name:match("%d+"))
  local e = (self.shown or {})[(self.page - 1) * Term.PER_PAGE + i + 1]
  if not e then return end
  self.selected = e
  drawSelected()
end

function CraftUI.onSort()
  self.craftSort = (self.craftSort == "ready") and "name" or "ready"
  CraftUI.draw()
end

local function craft(n)
  local s = self.selected
  if not s then Term.status("^gray;Спершу вибери рецепт") return end
  local k = maxPlan(s.r, n)
  if k <= 0 then Term.status("^red;Не вистачає ресурсів навіть із проміжним крафтом") return end
  local _, steps = CraftUI.plan(s.r, k, false)
  -- є проміжні кроки: показати план і чекати другого натискання
  local key = tostring(s.r) .. ":" .. k
  if #steps > 1 and self.confirm ~= key then
    self.confirm = key
    Term.status(string.format("^orange;x%d через: %s. Натисни ще раз", k, planText(steps)))
    return
  end
  self.confirm = nil
  local msg = {}
  for _, st in ipairs(steps) do
    msg[#msg + 1] = { i = st.r.i or {}, t = st.t, o = st.r.o, c = st.r.c or 1, p = st.r.p }
  end
  local pr = Term.ask("smartTerm_craftPlan", msg)
  if not pr then return end
  self.pending = { kind = "craft", promise = pr, recipe = s.r, steps = steps }
  Term.status("^gray;Крафчу...")
end

function onCraft1() craft(1) end
function onCraft10() craft(10) end
function onCraftMax()
  local s = self.selected
  if not s then return end
  local maxStack = Term.info(s.r.o).maxStack or 1000
  craft(math.max(1, math.floor(maxStack / (s.r.c or 1))))
end

-- результат: в інвентар; що не влізло (гра кидає під ноги) — у мережу
function CraftUI.onCraftDone(ok, r, p)
  local done = ok and type(r) == "table" and r.done or 0
  for k = 1, math.min(done, #(p.steps or {})) do
    local st = p.steps[k]
    for cur, amt in pairs(st.r.m or {}) do pcall(player.consumeCurrency, cur, amt * st.t) end
  end
  local t = ok and type(r) == "table" and r.times or 0
  if not t or t <= 0 or (r.failed and r.failed > 0) then
    Term.status(done > 0 and string.format("^orange;Зупинено на кроці %d: щось зникло зі скринь. Зроблене - у скринях", done + 1)
      or "^red;Не вийшло: інгредієнти зникли зі скринь")
    return
  end
  local rec = p.recipe
  local total = (rec.c or 1) * t
  local maxStack = Term.info(rec.o).maxStack or 1000
  local lost = 0
  local left = total
  while left > 0 do
    local n = math.min(left, maxStack)
    local before = player.hasCountOfItem({ name = rec.o, count = 1 }) or 0
    player.giveItem({ name = rec.o, count = n, parameters = rec.p and copy(rec.p) or nil })
    local after = player.hasCountOfItem({ name = rec.o, count = 1 }) or 0
    lost = lost + math.max(0, n - (after - before))
    left = left - n
  end
  if lost > 0 then
    local pos = world.entityPosition(player.id())
    world.sendEntityMessage(self.term, "smartTerm_rescue", rec.o, lost, pos)
    Term.status(string.format("^green;Готово: %d шт.^reset; Інвентар повний - %d шт. у скрині", total, lost))
  else
    Term.status(string.format("^green;Готово: %d шт. %s", total, Term.info(rec.o).label))
  end
end

function onMode()
  self.mode = (self.mode == "craft") and "store" or "craft"
  self.page = 1
  CraftUI.showMode()
  Term.draw()
end

-- слоти інгредієнтів лише показують (гра вимагає колбек для кожного слота)
function onIngr() end
