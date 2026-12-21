-- Smart Drones: вікно додаткових модулів рюкзака.
-- Модуль 1 - звичайний слот аугменту на самому рюкзаку (як у EPP).
-- Тут - додаткові модулі (кількість залежить від рівня рюкзака), зберігаються в персонажі (modstore.lua).
require "/scripts/smartdrone/modstore.lua"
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

local cleanItem = SmartDroneModStore.clean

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


-- ---- модуль 1: рідний слот аугменту на самому рюкзаку (parameters.currentAugment) ----
local augmentMap
local function augmentItemFor(aug)
  if type(aug) ~= "table" then return nil end
  if augmentMap == nil then
    -- таблиця 'назва аугменту -> предмет' з витягувача аугментів Frackin Universe
    local ok, m = pcall(root.assetJson, "/objects/augmentextractor/aex.object:augmentMap")
    augmentMap = (ok and type(m) == "table") and m or {}
  end
  local name = augmentMap[aug.name]
  if name and pcall(root.itemConfig, name) then return { name = name, count = 1 } end
  -- невідомий аугмент: показати його власну іконку й назву на предметі-носії
  for _, carrier in ipairs({ "thornsaugment", "nofallaugment", "extraspringaugment" }) do
    if pcall(root.itemConfig, carrier) then
      return { name = carrier, count = 1, parameters = {
        shortdescription = aug.displayName or aug.name or "Аугмент",
        inventoryIcon = aug.displayIcon, augment = aug } }
    end
  end
  return nil
end

local function nativeAugment(b)
  local a = b and b.parameters and b.parameters.currentAugment
  if type(a) == "table" and a.name then return a end
  return nil
end

local function refresh()
  local b = back()
  self.allowed = 0
  local mods = {}
  if b then
    local lv = PACKS[b.name]
    self.allowed = tonumber((self.extra or {})[tostring(lv)]) or (lv - 1)
    mods = SmartDroneModStore.get(b)
    local native = nativeAugment(b)
    local nm = native and (native.displayName or native.name) or "порожньо"
    nm = tostring(nm):gsub("%^[^;]*;", "")
    if utf8 and utf8.len(nm) and utf8.len(nm) > 18 then nm = nm:sub(1, utf8.offset(nm, 18) - 1) .. "..." end
    status(string.format("Рівень %d | модуль 1: %s", lv, nm))
  else
    status("^orange;Вдягни рюкзак дронів")
  end
  local native = nativeAugment(b)
  widget.setItemSlotItem("slot0", native and augmentItemFor(native) or nil)
  widget.setText("lbl0", native and ("^#7fd9ff;" .. "Модуль 1") or "^gray;Модуль 1")
  self.nativeName = native and (native.displayName or native.name) or nil
  for i = 1, SLOTS do
    local it = mods[i]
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
  return SmartDroneModStore.set(b, i, item)
end

function init()
  local ok, c = pcall(root.assetJson, "/smartdrones.config")
  self.extra = ok and c and c.modules and c.modules.extraSlots or {}
  refresh()
end

function update(dt)
  verifyNative(dt)
  -- рюкзак могли зняти/замінити, поки вікно відкрите
  local b = player.equippedItem("back")
  local native = nativeAugment(b)
  local name = (b and b.name or "") .. "|" .. (native and native.name or "")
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
    -- не збереглося: повернути все як було, нічого не губимо
    player.setSwapSlotItem(swap)
    if sb and sb.logWarn then sb.logWarn("[SmartDrones] module slot %s not saved (%s)", i, tostring(put and put.name)) end
    refresh()
    status("^red;Модуль не зберігся - повернув як було")
    return
  end
  widget.setItemSlotItem(name, put)
  refresh()
end

-- модуль 1 (рідний аугмент рюкзака, parameters.currentAugment): видно тут; можна поставити,
-- замінити або зняти. Гра може не дати змінити рюкзак із вікна - тоді все повертається як було.
local function augmentConfig(item)
  local aug = item.parameters and item.parameters.augment
  if not aug then
    local ok, c = pcall(root.itemConfig, item.name)
    aug = ok and c and c.config and c.config.augment
  end
  if type(aug) == "table" and aug.type == "back" then return copy(aug) end
  return nil
end

local function withAugment(b, aug)
  local nb = copy(b)
  nb.parameters = copy(b.parameters or {})
  nb.parameters.currentAugment = aug
  if next(nb.parameters) == nil then nb.parameters = nil end   -- порожня таблиця стала б JSON-масивом
  return nb
end

function onNative()
  local b = back()
  if not b then status("^orange;Вдягни рюкзак дронів") return end
  if self.nativeCheck then return end
  local native = nativeAugment(b)
  local swap = player.swapSlotItem()
  local put
  if swap then
    put = augmentConfig(swap)
    if not put then status("^red;Це не модуль для рюкзака") return end
    -- забрати один із курсора (повернемо, якщо гра не збереже)
    if (swap.count or 1) > 1 then
      local rest = copy(swap); rest.count = swap.count - 1
      player.setSwapSlotItem(rest)
    else
      player.setSwapSlotItem(nil)
    end
  elseif not native then
    return
  end
  local old = native and augmentItemFor(native) or nil
  if native and not old then status("^red;Не знаю, у який предмет повернути старий модуль") return end
  player.setEquippedItem("back", withAugment(b, put))
  self.nativeCheck = { timer = 0.5, want = put and put.name or nil, was = native and native.name or nil,
    old = old, taken = swap and SmartDroneModStore.clean(swap) or nil }
  status("^gray;Змінюю модуль 1...")
end

function verifyNative(dt)
  local c = self.nativeCheck
  if not c then return end
  c.timer = c.timer - dt
  if c.timer > 0 then return end
  self.nativeCheck = nil
  local now = nativeAugment(back())
  local nowName = now and now.name or nil
  if nowName ~= c.want then
    -- гра не дала змінити рюкзак: повернути взятий предмет, нічого не задвоювати
    if sb and sb.logWarn then sb.logWarn("[SmartDrones] native augment not changed: want %s, has %s", tostring(c.want), tostring(nowName)) end
    if c.taken then player.giveItem(c.taken) end
    refresh()
    status(c.want and "^orange;Гра не дала. Перетягни модуль на рюкзак в інвентарі"
      or "^orange;Гра не дала. Зніми витягувачем аугментів (FU)")
  else
    if c.old then player.giveItem(c.old) end
    refresh()
    status(c.want and "^green;Модуль 1 встановлено" or "^green;Модуль 1 знято - він в інвентарі")
  end
end

function close()
  pane.dismiss()
end
