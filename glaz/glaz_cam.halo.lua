-- Halo-only camera helper: JPEG capture and send as PHOTO chunks
-- (0x07 / 0x08), same wire as Frame's camera.min. No auto-exposure;
-- resolution is always 640 (Brilliant Halo Lua docs). ASCII only.
--
-- Before each capture the libmpix pipeline is set as Noa sets it
-- (brilliantlabsAR/noa-app, Apache-2.0; see NOTICE): debayer_2x2,
-- correct_black_level, correct_white_balance, jpeg_encode; with
-- args.denoise a 3x3 median denoise goes before the encoder.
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

local function set_pipeline(denoise, w, h)
  local mpix = frame.camera.mpix
  local op, p = mpix.op, {}
  op.debayer_2x2(p)
  op.correct_black_level(p)
  op.correct_white_balance(p)
  if denoise then op.kernel_denoise_3x3(p) end
  if w and h and op.resize_subsample then
    op.resize_subsample(p, w, h)
  end
  op.jpeg_encode(p)
  mpix.set_pipeline(p)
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

-- args: { quality = 'MEDIUM', denoise = false, width = nil, height = nil };
-- sensor capture is always 640 (Halo firmware); width/height downscale via
-- libmpix resize_subsample before JPEG encode. A firmware without mpix
-- keeps its own pipeline.
function M.start(args)
  local q = args and args.quality or 'MEDIUM'
  pcall(set_pipeline, args and args.denoise,
        args and args.width, args and args.height)
  frame.camera.capture({ resolution = 640, quality = q })
end

function M.send(jpeg)
  local n = frame.bluetooth.max_length() - 1
  for pos = 1, #jpeg, n do
    send_data(string.char(CHUNK) .. string.sub(jpeg, pos, pos + n - 1))
    collectgarbage('step')
  end
  send_data(string.char(END))
end

function M.capture_and_send(args)
  M.start(args)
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
    -- let go of each packet as it goes: Video sends frame after frame
    chunk = nil
    collectgarbage('step')
  end
end

return M
