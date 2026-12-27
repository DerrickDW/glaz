-- video.lua's part for Halo: glaz_cam (640 JPEG, Noa's pipeline, no auto
-- exposure). ASCII only.
local cam = require('glaz_cam')
local D = {}

function D.wake()
  cam.wake()
end

function D.sleep()
  cam.sleep()
end

function D.capture_and_send(args)
  cam.capture_and_send(args)
end

return D
