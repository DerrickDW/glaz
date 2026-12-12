-- photo.lua's part for Frame: camera.min + aim cross on the 640x400 panel.
-- ASCII only.
local camera = require('camera.min')
local D = {}

local AIM_X, AIM_Y = 261, 327
local ARM, GAP = 24, 8
local AIM_PALETTE = 7
local H_ARM = string.rep('\xFF', ARM // 8 * 2)
local V_ARM = string.rep('\x18', ARM)

function D.wake()
  frame.camera.power_save(false)
end

function D.sleep()
  frame.camera.power_save(true)
end

function D.warmup_step()
  camera.run_auto_exposure()
end

function D.capture_and_send(args)
  camera.capture_and_send(args)
end

function D.clamp_aim(x, y)
  local reach = ARM + GAP + 8
  x = math.max(reach, math.min(640 - reach, math.floor(x)))
  y = math.max(reach, math.min(400 - reach, math.floor(y)))
  return x, y
end

function D.default_aim()
  return AIM_X, AIM_Y
end

function D.draw_aim(x, y)
  local bitmap = frame.display.bitmap
  bitmap(x - GAP - ARM, y - 1, ARM, 2, AIM_PALETTE, H_ARM)
  bitmap(x + GAP, y - 1, ARM, 2, AIM_PALETTE, H_ARM)
  bitmap(x - 4, y - GAP - ARM, 8, 2, AIM_PALETTE, V_ARM)
  bitmap(x - 4, y + GAP, 8, 2, AIM_PALETTE, V_ARM)
end

return D
