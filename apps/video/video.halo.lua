-- video.lua's part for Halo: glaz_cam (640 JPEG, Noa's pipeline, optional
-- libmpix downscale, pipelined capture + BLE send, fast BLE interval while
-- recording). Streamed from the phone (0 B on Halo /lfs). ASCII only.
local cam = require('glaz_cam')
local D = {}
local saved_ci = nil

D.wake = cam.wake
D.sleep = cam.sleep
D.capture_and_send = cam.capture_and_send
D.start_capture = cam.start
D.send_jpeg = cam.send

function D.ready()
  return frame.camera.image_ready()
end

-- Drain the finished JPEG out of Halo's static 128 KB buffer into Lua RAM
-- so the next capture can start immediately in parallel with BLE send.
function D.take_jpeg()
  local parts = {}
  while true do
    local c = frame.camera.read(65536)
    if c == nil then break end
    parts[#parts + 1] = c
  end
  return #parts == 1 and parts[1] or (#parts > 1 and table.concat(parts) or nil)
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
