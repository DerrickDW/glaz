-- Halo-only camera helper: JPEG capture and send as PHOTO chunks
-- (0x07 / 0x08), same wire as Frame's camera.min. No auto-exposure;
-- resolution is always 640 (Brilliant Halo Lua docs). ASCII only.
local CHUNK, END = 0x07, 0x08
local M = {}

local function send_data(packet)
  local deadline = frame.time.utc() + 2
  while frame.time.utc() < deadline do
    if pcall(frame.bluetooth.send, packet) then return end
    frame.sleep(0.005)
  end
  error('Error sending photo data')
end

function M.wake()
  pcall(frame.camera.power_save, false)
end

function M.sleep()
  pcall(frame.camera.power_save, true)
end

function M.warmup()
  -- Halo has no frame.camera.auto; nothing to settle here.
end

-- args: { quality = 'MEDIUM', ... }; resolution ignored (always 640).
function M.capture_and_send(args)
  local q = args and args.quality or 'MEDIUM'
  frame.camera.capture({ resolution = 640, quality = q })
  while not frame.camera.image_ready() do
    frame.sleep(0.005)
  end
  local n = frame.bluetooth.max_length() - 1
  while true do
    local chunk = frame.camera.read(n)
    if chunk == nil then
      send_data(string.char(END))
      return
    end
    send_data(string.char(CHUNK) .. chunk)
  end
end

return M
