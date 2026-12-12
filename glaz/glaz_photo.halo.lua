-- Remote PHOTO_TAKE on Halo: same wire as Frame's glaz_photo, via glaz_cam.
-- ASCII only, see docs/PROTOCOL.md, "Remote".
local QUALITIES = { 'VERY_LOW', 'LOW', 'MEDIUM', 'HIGH', 'VERY_HIGH' }
local cam = require('glaz_cam')

return function(size, quality, idle, release_hardware, from)
  if not frame.bluetooth.is_connected() then return end
  cam.wake()
  for _ = 1, 50 do
    if pcall(frame.bluetooth.send, string.char(0x1A, from or 0)) then break end
    frame.sleep(0.01)
  end
  pcall(cam.capture_and_send, {
    quality = QUALITIES[quality] or 'MEDIUM',
  })
  if idle then release_hardware() end
end
