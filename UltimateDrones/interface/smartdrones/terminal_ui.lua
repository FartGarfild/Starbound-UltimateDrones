-- Smart Drones: вікно термінала складу (спільний список предметів мережі, як у Refined Storage).
-- Брати: ЛКМ - стак (або доповнити курсор), ПКМ - 1 шт. З предметом у курсорі - покласти в мережу.
-- 'Зсипати схоже' - з інвентаря в мережу лише те, що в мережі вже є.
local COLS, ROWS = 9, 6
local PER_PAGE = COLS * ROWS
local SORTS = { "name", "count", "category" }
local SORT_NAMES = { name = "Назва", count = "Кількість", category = "Категорія" }

-- нижній регістр для латиниці й кирилиці (string.lower кирилицю не чіпає)
local UP = "АБВГҐДЕЄЖЗИІЇЙКЛМНОПРСТУФХЦЧШЩЬЮЯЁЪЫЭ"
local LO = "абвгґдеєжзиіїйклмнопрстуфхцчшщьюяёъыэ"
local lowerMap
local function lowerUtf8(s)
  if not lowerMap then
    lowerMap = {}
    local up, lo = {}, {}
    for _, c in utf8.codes(UP) do up[#up + 1] = utf8.char(c) end
    for _, c in utf8.codes(LO) do lo[#lo + 1] = utf8.char(c) end
    for i = 1, #up do lowerMap[up[i]] = lo[i] end
  end
  s = string.lower(s or "")
  return (s:gsub(utf8.charpattern, function(ch) return lowerMap[ch] or ch end))
end
local function lower(s)
  -- якщо в грі нема бібліотеки utf8 - шукати хоча б без урахування латинського регістру
  local ok, r = pcall(lowerUtf8, s)
  if ok then return r end
  return string.lower(s or "")
end

local infoCache = {}
-- ---- категорії (вкладки): за типом предмета гри + словами в його category ----
SmartTermBuckets = { "all", "weapon", "armor", "tool", "res", "build", "furn", "food", "other" }
SmartTermBucketNames = { all = "Усі", weapon = "Зброя", armor = "Броня", tool = "Інстр", res = "Ресур",
  build = "Будів", furn = "Меблі", food = "Їжа", other = "Інше" }
local function has(s, words)
  for _, w in ipairs(words) do if s:find(w, 1, true) then return true end end
  return false
end
local WEAPON = { "sword", "axe", "dagger", "spear", "hammer", "mace", "whip", "fist", "boomerang", "chakram", "bow",
  "staff", "wand", "rifle", "pistol", "shotgun", "launcher", "gun", "weapon", "rapier", "katana", "scythe", "magnorb",
  "minigun", "cannon", "striker", "shield", "grenade", "throwable", "flail", "lance", "glaive", "sabre", "saber" }
local ARMOR = { "armour", "armor", "wear", "augment", "protectionpack", "collar" }
local TOOL = { "tool", "fishing", "detector", "hookshot", "translocator", "injector", "manipulator", "laser", "flashlight", "upgrader", "console" }
local FOOD = { "food", "drink", "seed", "ingredient", "produce", "egg", "medic", "farm" }
local BUILD = { "block", "platform", "material", "liquid", "tile" }
local FURN = { "decor", "furniture", "light", "storage", "door", "wire", "crafting", "trap", "spawner", "teleport",
  "container", "station", "terraformer", "pot", "bed", "breakable", "lamp", "sign", "fridge", "extract", "centrifuge" }
local RES = { "craftingmaterial", "rawmaterial", "resource", "currency", "ore", "bar", "fuel", "component", "refined" }

function SmartTermBucket(name, cfg)
  local cat = string.lower(tostring(cfg.category or "")):gsub("%^[^;]*;", "")
  local ok, typ = pcall(root.itemType, name)
  typ = ok and typ or ""
  if has(cat, FOOD) or typ == "consumable" then return "food" end
  if typ:find("armor", 1, true) or has(cat, ARMOR) then return "armor" end
  if typ:find("tool", 1, true) or typ == "flashlight" then return "tool" end
  if typ == "material" then return "build" end
  if has(cat, RES) or typ == "liquid" or typ == "currency" or typ == "coin" then return "res" end
  if typ == "activeitem" or typ == "thrownitem" or typ == "" then
    if has(cat, TOOL) then return "tool" end
    if has(cat, WEAPON) then return "weapon" end
  end
  if has(cat, BUILD) then return "build" end
  if typ == "object" or has(cat, FURN) then return "furn" end
  if typ == "activeitem" or typ == "thrownitem" then return "weapon" end
  if typ == "generic" and (cat == "" or cat == "craftingmaterial") then return "res" end
  return "other"
end

local function info(name)
  local c = infoCache[name]
  if c then return c end
  local ok, ic = pcall(root.itemConfig, name)
  local cfg = ok and ic and ic.config or {}
  c = {
    label = tostring(cfg.shortdescription or name):gsub("%^[^;]*;", ""),
    category = tostring(cfg.category or ""),
    maxStack = cfg.maxStack or 1000
  }
  c.bucket = SmartTermBucket(name, cfg)
  infoCache[name] = c
  return c
end

-- 1800 -> "1800", 25300 -> "25.3k", 1200000 -> "1.2M"
function SmartTermFmt(n)
  if n < 10000 then return tostring(n) end
  if n < 1000000 then
    local s = string.format("%.1fk", n / 1000)
    return (s:gsub("%.0k", "k"))
  end
  local s = string.format("%.1fM", n / 1000000)
  return (s:gsub("%.0M", "M"))
end

local function status(s) widget.setText("status", s or "") end

local function copy(v)
  if type(v) ~= "table" then return v end
  local r = {}
  for k, x in pairs(v) do r[k] = copy(x) end
  return r
end

local function clean(item)
  if not item then return nil end
  local out = { name = item.name, count = item.count or 1 }
  if type(item.parameters) == "table" and next(item.parameters) ~= nil and item.parameters[1] == nil then
    out.parameters = copy(item.parameters)
  end
  return out
end

local function sameKind(a, b)
  if not (a and b) or a.name ~= b.name then return false end
  local function empty(p) return p == nil or (type(p) == "table" and next(p) == nil) end
  if empty(a.parameters) and empty(b.parameters) then return true end
  if empty(a.parameters) or empty(b.parameters) then return false end
  return sb.printJson(a.parameters) == sb.printJson(b.parameters)
end

local function filtered()
  local out = {}
  local q = lower(self.query or "")
  local cat = self.cat or "all"
  for _, it in ipairs(self.items or {}) do
    local inf = info(it.name)
    if (cat == "all" or inf.bucket == cat)
      and (q == "" or lower(inf.label):find(q, 1, true) or lower(it.name):find(q, 1, true)) then
      out[#out + 1] = it
    end
  end
  local mode = self.sort
  table.sort(out, function(a, b)
    local ia, ib = info(a.name), info(b.name)
    if mode == "count" and a.count ~= b.count then return a.count > b.count end
    if mode == "category" and ia.category ~= ib.category then return ia.category < ib.category end
    if ia.label ~= ib.label then return lower(ia.label) < lower(ib.label) end
    return a.name < b.name
  end)
  return out
end

local function draw()
  if self.mode == "craft" and CraftUI then return CraftUI.draw() end
  local list = filtered()
  self.shown = list
  local pages = math.max(1, math.ceil(#list / PER_PAGE))
  if self.page > pages then self.page = pages end
  if self.page < 1 then self.page = 1 end
  widget.setText("page", self.page .. "/" .. pages)
  widget.setText("sort", SORT_NAMES[self.sort])
  local base = (self.page - 1) * PER_PAGE
  for i = 0, PER_PAGE - 1 do
    local it = list[base + i + 1]
    -- гра обрізає число в слоті до 1000, тож у слоті 1 шт., а справжня кількість — окремим підписом
    widget.setItemSlotItem("i" .. i, it and { name = it.name, count = 1, parameters = it.parameters } or nil)
    widget.setText("c" .. i, it and SmartTermFmt(it.count) or "")
  end
end

-- вкладки категорій (лише якщо вони є у вікні)
function drawTabs()
  for _, b in ipairs(SmartTermBuckets) do
    pcall(widget.setText, "tab_" .. b, (b == self.cat and "^#ffd24a;" or "") .. SmartTermBucketNames[b])
  end
end

function onTab(name)
  self.cat = name:gsub("^tab_", "")
  self.page = 1
  drawTabs()
  draw()
end

local function ask(msg, ...)
  if self.busy then return nil end
  self.busy = true
  return world.sendEntityMessage(self.term, msg, ...)
end

function init()
  self.term = pane.containerEntityId()
  self.items = {}
  self.page = 1
  self.sort = "name"
  self.query = ""
  self.listTimer = 0
  self.pending = nil
  self.busy = false
  self.mode = "store"
  self.cat = "all"
  -- у крафт-термінала сітка на 5 рядів (зверху вкладки категорій)
  local rows = config and config.getParameter and config.getParameter("gridRows")
  if rows then PER_PAGE = COLS * rows end
  drawTabs()
  -- крафт-термінал: той самий склад + вкладка крафту (craft_ui.lua)
  local isCraft = config and config.getParameter and config.getParameter("craftTerminal")
  if not isCraft then
    local ok, a = pcall(widget.active, "modeBtn")
    isCraft = ok and a == true
  end
  if isCraft then
    require "/interface/smartdrones/craft_ui.lua"
    Term = { info = info, lower = lower, status = status, ask = ask, fmt = SmartTermFmt,
      PER_PAGE = PER_PAGE, draw = function() draw() end, giveBack = function(it) if it and (it.count or 0) > 0 then player.giveItem(it) end end }
    CraftUI.init()
  end
  draw()
  status("^gray;Шукаю станцію...")
end

local function requestList()
  self.listPromise = world.sendEntityMessage(self.term, "smartTerm_list")
end

local function giveBack(item)
  if not item or (item.count or 0) <= 0 then return end
  player.giveItem(item)
end

function update(dt)
  if self.listPromise and self.listPromise:finished() then
    local r = self.listPromise:succeeded() and self.listPromise:result() or nil
    self.listPromise = nil
    if type(r) == "table" and r.hub then
      self.items = r.items or {}
      widget.setText("net", string.format("^gray;скринь: %d", r.containers or 0))
      if self.noHub ~= false then status("") end
      self.noHub = false
    elseif type(r) == "table" then
      self.items = {}
      self.noHub = true
      status("^orange;Поруч нема станції. Постав термінал біля логістичної станції")
    end
    draw()
  end
  self.listTimer = self.listTimer - dt
  if self.listTimer <= 0 and not self.listPromise and not self.busy then
    self.listTimer = 1.0
    requestList()
  end
  -- відповідь на дію (взяти / покласти / зсипати)
  local p = self.pending
  if p and p.promise:finished() then
    self.pending = nil
    self.busy = false
    local ok = p.promise:succeeded()
    local r = ok and p.promise:result() or nil
    if p.kind == "take" then
      if r and (r.count or 0) > 0 then
        local cur = player.swapSlotItem()
        if cur and sameKind(cur, r) then
          cur.count = cur.count + r.count
          player.setSwapSlotItem(cur)
        elseif not cur then
          player.setSwapSlotItem(r)
        else
          giveBack(r)
        end
      end
    elseif p.kind == "put" then
      if not ok then r = p.item end
      if r and (r.count or 0) > 0 then
        local cur = player.swapSlotItem()
        if not cur then player.setSwapSlotItem(r) else giveBack(r) end
        status("^orange;Не все вмістилось: " .. r.count .. " шт. повернуто")
      else
        status("")
      end
    elseif p.kind == "craft" and CraftUI then
      CraftUI.onCraftDone(ok, r, p)
    elseif p.kind == "dump" then
      if not ok then r = p.items end
      local back = 0
      for _, it in ipairs(r or {}) do giveBack(it); back = back + (it.count or 0) end
      status(back > 0 and ("^orange;Скрині заповнені: " .. back .. " шт. лишилось у тебе")
        or string.format("^green;Зсипано %d шт. (%d видів)", p.total, #p.items))
    end
    self.listTimer = 0
  end
  if CraftUI then CraftUI.update(dt) end
end

local function slotItem(name)
  local i = tonumber(name:match("%d+"))
  local list = self.shown or {}
  return list[(self.page - 1) * PER_PAGE + i + 1]
end

local function putCursor()
  local cur = player.swapSlotItem()
  if not cur then return false end
  local item = clean(cur)
  local pr = ask("smartTerm_put", item)
  if not pr then return true end
  player.setSwapSlotItem(nil)
  self.pending = { kind = "put", promise = pr, item = item }
  return true
end

local function take(name, count)
  local it = slotItem(name)
  if not it then return end
  local cur = player.swapSlotItem()
  local maxStack = info(it.name).maxStack
  local n = count
  if not n then
    n = maxStack
    if cur and sameKind(cur, it) then n = maxStack - cur.count end
  end
  n = math.min(n, it.count)
  if n <= 0 then return end
  local pr = ask("smartTerm_take", { name = it.name, parameters = it.parameters }, n)
  if pr then self.pending = { kind = "take", promise = pr } end
end

function onItem(name)
  if self.mode == "craft" and CraftUI then return CraftUI.onItem(name) end
  local cur = player.swapSlotItem()
  local it = slotItem(name)
  if cur and not (it and sameKind(cur, it)) then putCursor() return end
  if cur and it and sameKind(cur, it) and cur.count >= info(it.name).maxStack then putCursor() return end
  take(name)
end

function onItemRight(name)
  if self.mode == "craft" and CraftUI then return CraftUI.onItem(name) end
  local cur = player.swapSlotItem()
  local it = slotItem(name)
  if cur and not (it and sameKind(cur, it)) then putCursor() return end
  take(name, 1)
end

-- з інвентаря в мережу - лише те, що в мережі вже є (вугілля до вугілля), без зброї й речей з параметрами
function onDump()
  if self.busy then return end
  local items, total = {}, 0
  local seen = {}
  for _, it in ipairs(self.items or {}) do
    local plain = it.parameters == nil or (type(it.parameters) == "table" and next(it.parameters) == nil)
    if plain and not seen[it.name] then
      seen[it.name] = true
      local n = player.hasCountOfItem({ name = it.name, count = 1 }) or 0
      if n > 0 then
        local got = player.consumeItem({ name = it.name, count = n })
        if got then
          items[#items + 1] = { name = it.name, count = n }
          total = total + n
        end
      end
    end
  end
  if #items == 0 then status("^gray;У тебе нема того, що вже лежить у скринях") return end
  local pr = ask("smartTerm_putMany", items)
  if not pr then for _, it in ipairs(items) do giveBack(it) end return end
  self.pending = { kind = "dump", promise = pr, items = items, total = total }
end

function onSearch()
  self.query = widget.getText("search") or ""
  self.page = 1
  draw()
end

function onSort()
  if self.mode == "craft" and CraftUI then return CraftUI.onSort() end
  for i, s in ipairs(SORTS) do
    if s == self.sort then self.sort = SORTS[i % #SORTS + 1] break end
  end
  draw()
end

function onPrev() self.page = self.page - 1; draw() end
function onNext() self.page = self.page + 1; draw() end

function close() pane.dismiss() end
