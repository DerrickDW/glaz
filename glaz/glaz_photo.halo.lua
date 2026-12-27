-- Remote PHOTO_TAKE on Halo: same wire as Frame's glaz_photo, via glaz_cam.
-- ASCII only, see docs/PROTOCOL.md, "Remote".
--
-- A remote photo (from 0, filed with Camera's) takes Camera's denoise,
-- read here from the settings the glasses keep (glaz_host.lua's
-- SETTINGS_FILE): glaz.lua passing it would cost Frame heap it has not
-- got. Translate's (from 255) never denoises.
local QUALITIES = { 'VERY_LOW', 'LOW', 'MEDIUM', 'HIGH', 'VERY_HIGH' }
local SETTINGS_FILE = 'settings.txt'
local cam = require('glaz_cam')

local function camera_denoises()
  local ok, fh = pcall(frame.file.open, SETTINGS_FILE, 'read')
  if not ok or not fh then return false end
  local on = false
  while true do
    local line = fh:read()
    if line == nil then break end
    if line == 'photo.denoise=on' then on = true end
  end
  fh:close()
  return on
end

return function(size, quality, idle, release_hardware, from)
  if not frame.bluetooth.is_connected() then return end
  cam.wake()
  for _ = 1, 50 do
    if pcall(frame.bluetooth.send, string.char(0x1A, from or 0)) then break end
    frame.sleep(0.01)
  end
  local ok, denoise = pcall(camera_denoises)
  if not ok and glaz_break(denoise) then error(denoise, 0) end
  pcall(cam.capture_and_send, {
    quality = QUALITIES[quality] or 'MEDIUM',
    denoise = (from or 0) == 0 and ok and denoise,
  })
  if idle then release_hardware() end
end
