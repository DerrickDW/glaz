-- Menu module: take a photo and send it to the host. ASCII only, see
-- docs/PROTOCOL.md.
--
--   single tap -- take a photo
--   double tap -- back to the menu (handled by glaz.lua)
--
-- The glasses cannot show a JPEG, so a photo only makes sense with a host:
-- it is sent over Bluetooth in chunks (flags 0x07 / 0x08) and the host
-- saves it. With no host connected the module says so and does not shoot.
--
-- Capture is the part's (Frame: camera.min + auto exposure; Halo: glaz_cam
-- at 640 px, Noa's mpix pipeline, no AE). Before each photo it sends
-- PHOTO_FROM [0x1A, 0].
--
-- Frame draws a cross at the photo's centre (aim_x / aim_y). Halo skips
-- the cross on the round panel.
--
-- The camera is powered only while this module is open, unless a
-- Timeseries series is running in the background.
local D = select(2, ...)
local _M = {}

_M.label = 'Camera'
_M.mode = 'app'
_M.background = false

local RESOLUTION = 512
local QUALITY    = 'HIGH'
local QUALITIES  = { VERY_LOW = true, LOW = true, MEDIUM = true, HIGH = true,
                     VERY_HIGH = true }

-- denoise: Halo's mpix only; Frame's camera.min passes it by.
local function capture_args()
  local res = _M.host.setting('resolution', RESOLUTION)
  if res % 2 ~= 0 or res < 100 or res > 720 then res = RESOLUTION end
  local q = _M.host.setting('quality', QUALITY)
  if not QUALITIES[q] then q = QUALITY end
  return { resolution = res, quality = q, pan = 0, raw = false,
           denoise = _M.host.setting('denoise', 'off') == 'on' }
end

local WARMUP = 1.5
local AE_STEP = 0.1
local PHOTO_FROM = 0x1A

local function aim()
  local dx, dy = D.default_aim()
  local x = _M.host.setting('aim_x', dx)
  local y = _M.host.setting('aim_y', dy)
  return D.clamp_aim(x, y)
end

function _M.draw()
  local x, y = aim()
  D.draw_aim(x, y)
end

local opened_at = 0
local shots = 0
local failed = false
local beside = nil

local function status()
  if not frame.bluetooth.is_connected() then
    return 'no host'
  end
  if failed then
    return 'send failed, tap = photo'
  end
  if shots == 0 then
    return 'tap = photo'
  end
  return 'sent ' .. shots .. ', tap = photo'
end

function _M.start(ctx)
  beside = ctx and ctx.background
  D.wake()
  opened_at = frame.time.utc()
  shots = 0
  failed = false
end

function _M.tick()
  pcall(D.warmup_step)
  return status()
end

function _M.on_tap()
  if not frame.bluetooth.is_connected() then
    return 'no host'
  end

  while frame.time.utc() - opened_at < WARMUP do
    pcall(D.warmup_step)
    frame.sleep(AE_STEP)
  end

  for _ = 1, 50 do
    if pcall(frame.bluetooth.send, string.char(PHOTO_FROM, 0)) then break end
    frame.sleep(0.01)
  end

  local ok = pcall(D.capture_and_send, capture_args())
  failed = not ok
  if not ok then
    return status()
  end
  shots = shots + 1
  return status()
end

function _M.stop()
  if beside ~= 'Time series' then pcall(D.sleep) end
end

return _M
