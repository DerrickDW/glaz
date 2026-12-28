-- brightness.lua's part for Halo: uses frame.display.brightness(0..100)
-- instead of set_brightness(-2..2), because Halo's firmware saves
-- set_brightness() to NVS without applying it to the panel live
-- (lua_display.c). ASCII only.
local D = {}

local PCT = { [-2] = 10, [-1] = 25, [0] = 50, [1] = 75, [2] = 100 }

function D.get_level()
  if frame.display.glaz_brightness ~= nil then
    return frame.display.glaz_brightness
  end
  local ok, pct = pcall(frame.display.brightness)
  if ok and type(pct) == 'number' then
    local best, diff = 0, 101
    for l = -2, 2 do
      local d = math.abs(PCT[l] - pct)
      if d < diff then best, diff = l, d end
    end
    return best
  end
  return 0
end

function D.set_level(level)
  frame.display.glaz_brightness = level
end

function D.set_brightness(level)
  frame.display.brightness(PCT[level] or 50)
end

-- '50% (0)' fits the circle at every HUD scale; Frame keeps its full scale.
function D.scale_text(preview)
  return string.format('%d%% (%d)', PCT[preview] or 50, preview)
end

return D
