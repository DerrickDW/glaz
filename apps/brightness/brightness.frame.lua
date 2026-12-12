-- brightness.lua's part for Frame: panel brightness via set_brightness.
-- ASCII only.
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

return D
