-- video.lua's part for Halo: glaz_cam (640 JPEG, Noa's pipeline, optional
-- libmpix downscale, fast BLE interval while recording). ASCII only.
local cam = require('glaz_cam')
local D = {}
local saved_ci = nil

function D.wake()
  cam.wake()
end

function D.sleep()
  cam.sleep()
end

function D.capture_and_send(args)
  cam.capture_and_send(args)
end

-- Request a 7.5 ms BLE connection interval while recording at max fps for
-- higher throughput, and restore the previous interval on stop.
function D.fast_link(on)
  local ci = frame.bluetooth.connection_interval
  if not ci then return end
  if on then
    local ok, cur = pcall(ci)
    saved_ci = ok and type(cur) == 'number' and cur or 30
    pcall(ci, 7.5)
  elseif saved_ci then
    pcall(ci, saved_ci)
    saved_ci = nil
  end
end

return D
