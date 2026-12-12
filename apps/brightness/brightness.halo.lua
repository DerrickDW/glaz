-- brightness.lua's part for Halo: same -2..2 set_brightness as Frame,
-- compact scale line for the round panel (docs/DEVICES.md). ASCII only.
local D = {}

function D.get_level()
  return frame.display.glaz_brightness
end

function D.set_level(level)
  frame.display.glaz_brightness = level
end

function D.set_brightness(level)
  frame.display.set_brightness(level)
end

-- '1 (-2..2)' fits the circle; Frame keeps the full scale in brightness.lua.
function D.scale_text(preview, min, max)
  return string.format('%d (%d..%d)', preview, min, max)
end

return D
