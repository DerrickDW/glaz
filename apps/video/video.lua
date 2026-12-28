-- Menu module: video, a rough clip of camera frames. ASCII only, see
-- docs/PROTOCOL.md, "Video".
--
--   single tap -- start / stop recording
--   double tap -- back; a recording goes on in the background, a frame
--                 a second
--
-- The glasses keep nothing: every frame is a JPEG, sent as soon as it is
-- taken, as fast as the link takes them -- about 1 to 3 a second over
-- Bluetooth, so a rough clip, not real video, and no sound. The phone
-- saves the frames and makes an MP4 of them when the clip ends (the
-- Photos tab, Videos). With no host connected it says so and does not
-- start.
--
-- Capture is the part's (Halo: glaz_cam, Noa's pipeline); there is no
-- Frame part, so Frame has no Video. Halo streams it from the phone
-- (docs/HALO.md, "Thin client").
--
-- Messages, glasses -> phone:
--   VIDEO      [0x34, 1]     a clip begins
--   PHOTO_FROM [0x1A, 254]   the photo that follows is a frame of it
--                            (0x07 / 0x08 chunks, as Camera's)
--   VIDEO      [0x34, 0]     the clip ends
local D = select(2, ...)
local _M = {}

_M.label = 'Video'
_M.mode = 'app'

local VIDEO      = 0x34
local PHOTO_FROM = 0x1A
local FRAME      = 254
local QUALITY    = 'MEDIUM'
local QUALITIES  = {
  VERY_LOW = true, LOW = true, MEDIUM = true, HIGH = true, VERY_HIGH = true,
}
-- Halo's sensor is always 640x480; smaller sizes downscale in libmpix
-- before JPEG encode for smaller frames and higher frame rates.
local SIZES = { ['640'] = {}, ['480'] = { 480, 352 }, ['320'] = { 320, 240 } }
local FPS   = { max = 0, ['2'] = 0.5, ['1'] = 1, ['0.5'] = 2 }

local started = nil       -- utc() when the clip began; nil when not
local frames  = 0         -- frames sent
local lost    = 0         -- frames the link did not take
local beside  = nil       -- the module in the background when opened

local function send(packet)
  for _ = 1, 50 do
    if pcall(frame.bluetooth.send, packet) then return true end
    frame.sleep(0.01)
  end
  return false
end

-- Three short rows: what the round screen holds.
local function screen()
  if not started then
    if not frame.bluetooth.is_connected() then return 'no host' end
    if frames > 0 then
      return string.format('sent %d frames\ntap = record', frames)
    end
    return 'tap = record'
  end
  local s = math.floor(frame.time.utc() - started)
  local text = string.format('REC %d:%02d\n%d frames\n', s // 60, s % 60,
                             frames)
  if lost > 0 then return text .. lost .. ' lost' end
  return text .. 'tap = stop'
end

local function fps_setting()
  local f = _M.host.setting('fps', 'max')
  return FPS[f] ~= nil and f or 'max'
end

-- One frame, taken and sent; the loop waits meanwhile.
local function shoot()
  if not send(string.char(PHOTO_FROM, FRAME)) then
    lost = lost + 1
    return
  end
  local q = _M.host.setting('quality', QUALITY)
  if not QUALITIES[q] then q = QUALITY end
  local sz = SIZES[_M.host.setting('resolution', '640')] or SIZES['640']
  _M.period = FPS[fps_setting()]
  if pcall(D.capture_and_send, { quality = q, width = sz[1], height = sz[2] }) then
    frames = frames + 1
  else
    lost = lost + 1
    pcall(D.wake)   -- put to sleep by another module, say
  end
end

local function begin()
  if not frame.bluetooth.is_connected() then return end
  pcall(D.wake)
  if not send(string.char(VIDEO, 1)) then return end
  started = frame.time.utc()
  frames, lost = 0, 0
  _M.rec = true
  local f = fps_setting()
  _M.period = FPS[f]
  if f == 'max' and D.fast_link then pcall(D.fast_link, true) end
end

local function finish()
  if not started then return end
  send(string.char(VIDEO, 0))
  started = nil
  _M.rec = false
  _M.period = nil
  if D.fast_link then pcall(D.fast_link, false) end
end

-- Keeps recording off screen; stopped for good otherwise.
function _M.background()
  return started ~= nil
end

-- not left alone while recording: APP_TIMEOUT would close it
function _M.busy()
  return started ~= nil
end

function _M.start(ctx)
  beside = ctx and ctx.background
  frames, lost = 0, 0
  pcall(D.wake)
end

function _M.tick()
  if started and not frame.bluetooth.is_connected() then
    finish()   -- nobody to send to; the phone keeps what it got
  elseif started then
    shoot()
  end
  return screen()
end

function _M.on_tap()
  if started then finish() else begin() end
  return screen()
end

function _M.stop()
  finish()
  if beside ~= 'Time series' then pcall(D.sleep) end
end

return _M
