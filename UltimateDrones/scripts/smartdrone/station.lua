-- Smart Drones: фільтр крафту станції за її предметом (верстак, піч, машини FU),
-- з урахуванням рівня апгрейду. Спільне для крафт-термінала й вікна «Станції».
SmartStation = {}

function SmartStation.filter(item)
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

