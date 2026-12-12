-- photo.lua's part for Halo: glaz_cam capture; no aim cross (round panel).
-- ASCII only.
local cam = require('glaz_cam')
local D = {}

function D.wake()
  cam.wake()
end

function D.sleep()
  cam.sleep()
end

function D.warmup_step()
  cam.warmup()
end

function D.capture_and_send(args)
  -- Halo only captures 640; keep quality from the phone.
  cam.capture_and_send(args)
end

function D.clamp_aim(x, y)
  return x, y
end

function D.default_aim()
  return 128, 128
end

function D.draw_aim(_x, _y)
  -- Status text is enough on the round panel.
end

return D
