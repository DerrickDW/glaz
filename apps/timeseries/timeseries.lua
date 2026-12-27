-- Menu module: time series -- a photo every N seconds, sent to the host.
-- ASCII only, see docs/PROTOCOL.md.
--
--   tilt right / left -- next / previous interval: 1 2 4 8 10 20 30 40 60 s
--   single tap        -- start / stop shooting
--   double tap        -- back; a running series keeps shooting in the
--                        background, and the background icon shows
-- Screen: the interval scale (brackets mark the choice, as in Brightness),
-- the status, and how many photos were sent and how many failed.
--
-- Capture is the part's (Frame: camera.min; Halo: glaz_cam). Same wire as
-- apps/photo/photo.lua (0x07 / 0x08). PHOTO_FROM [0x1A, series] per shot.
local D = select(2, ...)
local _M = {}

_M.label = 'Time series'
_M.mode = 'app'

local INTERVALS  = { 1, 2, 4, 8, 10, 20, 30, 40, 60 }
local RESOLUTION = 512
local QUALITY    = 'MEDIUM'
local QUALITIES  = { VERY_LOW = true, LOW = true, MEDIUM = true, HIGH = true,
                     VERY_HIGH = true }
local WARMUP     = 1.5
local PHOTO_FROM = 0x1A

local idx      = 3
local shooting = false
local next_at  = 0
local sent     = 0
local failed   = 0
local series   = 0

local function interval() return INTERVALS[idx] end

-- The intervals, the choice in brackets; with the part's D.span (Halo's
-- narrow rows) only that many on each side of it.
local function scale()
  local parts, lo, hi = {}, 1, #INTERVALS
  if D.span then
    lo, hi = math.max(1, idx - D.span), math.min(#INTERVALS, idx + D.span)
  end
  for i = lo, hi do
    local v = INTERVALS[i]
    parts[#parts + 1] = (i == idx) and ('[' .. v .. ']') or tostring(v)
  end
  return table.concat(parts, ' ') .. ' s'
end

local function status()
  if not shooting then return 'stopped, tap = start' end
  if not frame.bluetooth.is_connected() then return 'no host, waiting' end
  local wait = math.max(0, math.ceil(next_at - frame.time.utc()))
  return 'next in ' .. wait .. 's, tap = stop'
end

local function screen()
  return scale() .. '\n' .. status() .. '\n' ..
         string.format('sent %d  failed %d', sent, failed)
end

function _M.background()
  return shooting
end

local function shoot()
  for _ = 1, 50 do
    if pcall(frame.bluetooth.send, string.char(PHOTO_FROM, series)) then
      break
    end
    frame.sleep(0.01)
  end
  local res = _M.host.setting('resolution', RESOLUTION)
  if res % 2 ~= 0 or res < 100 or res > 720 then res = RESOLUTION end
  local q = _M.host.setting('quality', QUALITY)
  if not QUALITIES[q] then q = QUALITY end
  local ok = pcall(D.capture_and_send, {
    resolution = res, quality = q, pan = 0, raw = false,
  })
  if ok then
    sent = sent + 1
  else
    failed = failed + 1
    pcall(D.wake)
  end
end

function _M.tick()
  if shooting then
    pcall(D.warmup_step)
    local now = frame.time.utc()
    if now >= next_at and frame.bluetooth.is_connected() then
      shoot()
      next_at = next_at + interval()
      if next_at <= now then next_at = now + interval() end
      next_at = math.max(next_at, frame.time.utc())
    end
  end
  return screen()
end

function _M.on_tap()
  if shooting then
    shooting = false
    pcall(D.sleep)
  else
    shooting = true
    sent, failed = 0, 0
    local want = _M.host.setting('interval', 0)
    for i, v in ipairs(INTERVALS) do
      if v == want then idx = i end
    end
    -- 1..253: 254 is Video's frames, 255 Translate's (PHOTO_FROM)
    series = math.floor(frame.time.utc()) % 253 + 1
    if series == _M.host.pref('series', 0) then series = series % 253 + 1 end
    _M.host.set_pref('series', series)
    pcall(D.wake)
    next_at = frame.time.utc() + WARMUP
  end
  return screen()
end

function _M.on_roll(dir)
  local i = idx + dir
  if i < 1 or i > #INTERVALS then return nil end
  idx = i
  if shooting then
    next_at = math.min(next_at, frame.time.utc() + interval())
  end
  return screen()
end

function _M.stop()
  shooting = false
  pcall(D.sleep)
end

return _M
