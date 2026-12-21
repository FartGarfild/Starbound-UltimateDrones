-- Smart Drones: вкладка крафту термінала.
-- Станції кладуться в слоти термінала (предмети-станції), рецепти — зі списку, який робить
-- make_recipe_index.py (/smartdrones_recipes.json). Інгредієнти беруться з мережі станції,
-- пікселі — з гравця. Результат — в інвентар; якщо там нема місця — у мережу.
CraftUI = {}
local CRAFT_SORTS = { "ready", "name" }
local CRAFT_SORT_NAMES = { ready = "Доступні", name = "Назва" }
local INGR = 8

local function copy(v)
  if type(v) ~= "table" then return v end
  local r = {}
  for k, x in pairs(v) do r[k] = copy(x) end
  return r
end

local function loadIndex()
  local ok, idx = pcall(root.assetJson, "/smartdrones_recipes.json")
  if not ok or type(idx) ~= "table" or type(idx.recipes) ~= "table" then return nil end
  local byGroup = {}
  for _, r in ipairs(idx.recipes) do
    for _, g in ipairs(r.g or {}) do
      byGroup[g] = byGroup[g] or {}
      table.insert(byGroup[g], r)
    end
  end
  return { recipes = idx.recipes, byGroup = byGroup }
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
  for _, w in ipairs({ "stations", "stLbl", "selName", "x1", "x10", "xmax", "money" }) do widget.setVisible(w, craft) end
  for i = 0, INGR - 1 do widget.setVisible("g" .. i, craft); widget.setVisible("gc" .. i, craft) end
  for _, w in ipairs({ "itemGrid", "bufLbl", "help", "dump" }) do widget.setVisible(w, not craft) end
  widget.setText("modeBtn", craft and "Склад" or "Крафт")
end

-- які групи рецептів дають станції в слотах (+ ручний крафт "plain")
local function refreshStations()
  local items = widget.itemGridItems("stations") or {}
  local key = {}
  for i = 1, 8 do
    local it = items[i]
    key[#key + 1] = it and (it.name .. (it.parameters and it.parameters.startingUpgradeStage or "")) or "-"
  end
  key = table.concat(key, ",")
  if key == self.stationKey then return end
  self.stationKey = key
  local groups = { plain = { requiresBlueprint = true } }
  local names, bad = {}, 0
  for i = 1, 8 do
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
  local m = {}
  for _, it in ipairs(self.items or {}) do
    if it.parameters == nil or next(it.parameters) == nil then m[it.name] = (m[it.name] or 0) + it.count end
  end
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
        if not e.requiresBlueprint or known(r.o) then
          local inf = Term.info(r.o)
          if q == "" or Term.lower(inf.label):find(q, 1, true) or Term.lower(r.o):find(q, 1, true) then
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
  widget.setText("money", "")
  if not s then
    widget.setText("selName", "^gray;Вибери рецепт у списку")
    return
  end
  local r = s.r
  local have = self.have or {}
  widget.setText("selName", string.format("%s x%d  ^gray;(можна: %d)", Term.info(r.o).label, r.c or 1, times(r, have)))
  for i, inp in ipairs(r.i or {}) do
    if i > INGR then break end
    local h = have[inp[1]] or 0
    widget.setItemSlotItem("g" .. (i - 1), { name = inp[1], count = 1 })
    widget.setText("gc" .. (i - 1), string.format("%s%s/%d", h >= inp[2] and "^green;" or "^red;", Term.fmt(h), inp[2]))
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
  local can = times(s.r, self.have or {})
  n = math.min(n, can)
  if n <= 0 then Term.status("^red;Не вистачає інгредієнтів") return end
  local pr = Term.ask("smartTerm_craft", s.r.i or {}, n)
  if not pr then return end
  self.pending = { kind = "craft", promise = pr, recipe = s.r }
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
  local t = ok and type(r) == "table" and r.times or 0
  if t <= 0 then Term.status("^red;Не вийшло: інгредієнти зникли зі скринь") return end
  local rec = p.recipe
  for cur, amt in pairs(rec.m or {}) do pcall(player.consumeCurrency, cur, amt * t) end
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
