-- Масштаб спрайта дрона з /smartdrones.config, розділ "spriteScale" (ключ = тип монстра).
-- Працює через transformationGroup "scale" в анімації, тож не чіпає фізику й колізію.
SmartSpriteScale = SmartSpriteScale or {}

function SmartSpriteScale.get(monsterType)
  local ok, c = pcall(root.assetJson, "/smartdrones.config")
  local t = ok and type(c) == "table" and c.spriteScale or nil
  if type(t) ~= "table" then return 1 end
  local v = t[monsterType]
  if type(v) ~= "number" then v = t.default end
  if type(v) ~= "number" or v <= 0 then return 1 end
  return math.max(0.1, math.min(v, 4))
end

function SmartSpriteScale.apply(monsterType)
  local s = SmartSpriteScale.get(monsterType)
  if not (animator and animator.resetTransformationGroup) then return s end
  pcall(animator.resetTransformationGroup, "scale")
  if s ~= 1 then pcall(animator.scaleTransformationGroup, "scale", { s, s }) end
  return s
end
