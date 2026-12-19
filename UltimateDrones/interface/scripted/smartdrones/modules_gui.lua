-- Smart Drones: вікно додаткових модулів рюкзака.
-- Модуль 1 — звичайний слот аугменту на самому рюкзаку (як у EPP).
-- Тут — додаткові модулі (кількість залежить від рівня рюкзака), зберігаються в параметрах рюкзака.
local PACKS = {
  smartdronepack = 1, smartdronepack2 = 2, smartdronepack3 = 3, smartdronepack4 = 4,
  smartcombatpack = 1, smartcombatpack2 = 2, smartcombatpack3 = 3, smartcombatpack4 = 4,
  smartcombopack = 1, smartcombopack2 = 2, smartcombopack3 = 3, smartcombopack4 = 4,
  smartbuilderpack = 1, smartbuilderpack2 = 2, smartbuilderpack3 = 3, smartbuilderpack4 = 4
}
local SLOTS = 3

local function status(t) widget.setText("status", t) end

local function copy(v)
  if type(v) ~= "table" then return v end
  local r = {}
  for k, x in pairs(v) do r[k] = copy(x) end
  return r
end

-- порожня Lua-таблиця в Starbound може стати JSON-масивом "[]", а предмет з parameters = []
-- гра не може прочитати (модуль «зникає»). Тому parameters лишаємо лише непорожні.
local function cleanItem(item)
  if type(item) ~= "table" or type(item.name) ~= "string" then return nil end
  local out = { name = item.name, count = 1 }
  local p = item.parameters
  if type(p) == "table" and next(p) ~= nil and p[1] == nil then out.parameters = copy(p) end
  return out
end

local function isModule(item)
  if type(item) ~= "table" or not item.name then return false end
  local aug = item.parameters and item.parameters.augment
  if not aug then
    local ok, c = pcall(root.itemConfig, item.name)
    aug = ok and c and c.config and c.config.augment
  end
  return type(aug) == "table" and aug.type == "back"
end

local function back()
  local b = player.equippedItem("back")
  if b and PACKS[b.name] then return b end
  return nil
end

local function refresh()
  local b = back()
  self.allowed = 0
  local mods = {}
  if b then
    local lv = PACKS[b.name]
    self.allowed = tonumber((self.extra or {})[tostring(lv)]) or (lv - 1)
    mods = (b.parameters and b.parameters.smartModules) or {}
    status(string.format("Рюкзак рівня %d: додаткових модулів %d", lv, self.allowed))
  else
    status("^orange;Вдягни рюкзак дронів")
  end
  for i = 1, SLOTS do
    local it = cleanItem(mods[tostring(i)])
    widget.setItemSlotItem("slot" .. i, it)
    if i <= self.allowed then
      widget.setText("lbl" .. i, "Модуль " .. (i + 1))
    else
      widget.setText("lbl" .. i, it and "^orange;забери" or "^gray;недоступно")
    end
  end
end

local function save(i, item)
  local b = back()
  if not b then return false end
  b.parameters = b.parameters or {}
  local mods = b.parameters.smartModules or {}
  mods[tostring(i)] = item
  b.parameters.smartModules = mods
  player.setEquippedItem("back", b)
  return true
end

function init()
  local ok, c = pcall(root.assetJson, "/smartdrones.config")
  self.extra = ok and c and c.modules and c.modules.extraSlots or {}
  refresh()
end

local function verify(dt)
  local c = self.check
  if not c then return end
  c.timer = c.timer - dt
  if c.timer > 0 then return end
  self.check = nil
  local b = back()
  local stored = b and b.parameters and b.parameters.smartModules and b.parameters.smartModules[tostring(c.slot)]
  local want = c.item and c.item.name
  local got = type(stored) == "table" and stored.name or nil
  if got ~= want then
    if sb and sb.logWarn then
      sb.logWarn("[SmartDrones] module slot %s not saved: want %s, back has %s (back=%s)", c.slot, tostring(want), tostring(got), b and b.name or "none")
    end
    refresh()
    if c.item then
      player.giveItem(c.item)
      status("^red;Модуль не зберігся в рюкзаку — повернув його в інвентар")
    end
  end
end

function update(dt)
  verify(dt)
  -- рюкзак могли зняти/замінити, поки вікно відкрите
  local b = player.equippedItem("back")
  local name = b and b.name or ""
  if name ~= self.lastBack then
    self.lastBack = name
    refresh()
  end
end

function onSlot(name)
  local i = tonumber(name:match("%d+"))
  if not i then return end
  if not back() then status("^orange;Вдягни рюкзак дронів") return end
  local swap = player.swapSlotItem()
  local cur = widget.itemSlotItem(name)
  if swap and i > self.allowed then status("^red;Цей слот недоступний на цьому рівні") return end
  if swap and not isModule(swap) then status("^red;Це не модуль для рюкзака") return end
  local put = nil
  if swap then
    put = cleanItem(swap)
    if (swap.count or 1) > 1 then
      if cur then status("^red;Спершу забери модуль зі слота") return end
      local rest = copy(swap); rest.count = swap.count - 1
      player.setSwapSlotItem(rest)
    else
      player.setSwapSlotItem(cur)
    end
  else
    if not cur then return end
    player.setSwapSlotItem(cur)
  end
  if not save(i, put) then
    -- рюкзак зник між перевірками: повертаємо як було
    player.setSwapSlotItem(swap)
    status("^red;Рюкзак не знайдено")
    return
  end
  widget.setItemSlotItem(name, put)
  -- перевірити, що гра справді зберегла рюкзак; якщо ні — повернути модуль, а не загубити
  self.check = { slot = i, item = put, timer = 0.5 }
  refresh()
end

function close()
  pane.dismiss()
end
