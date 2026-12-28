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

local VIDEO, PHOTO_FROM, FRAME = 0x34, 0x1A, 254
local QUALITY = 'MEDIUM'
local QUALITIES = {
  VERY_LOW = true, LOW = true, MEDIUM = true, HIGH = true, VERY_HIGH = true,
}
-- Halo's sensor is always 640x480; smaller sizes downscale in libmpix
-- before JPEG encode (all 4:3 and 16-px macroblock multiples).
local SIZES = {
  ['640'] = {}, ['480'] = { 480, 352 },
  ['320'] = { 320, 240 }, ['192'] = { 192, 144 },
}
local FPS = { max = 0, ['2'] = 0.5, ['1'] = 1, ['0.5'] = 2 }

local started, frames, lost, pending = nil, 0, 0, false
local shown_s, shown_f, shown_l, beside = -1, 0, 0, nil

local function send(packet)
  for _ = 1, 50 do
    if pcall(frame.bluetooth.send, packet) then return true end
    frame.sleep(0.01)
  end
  return false
end

-- Three short rows: what the round screen holds. While recording, refresh
-- once a second (or on lost) so glaz.lua skips per-frame OLED redraws.
local function screen()
  if not started then
    if not frame.bluetooth.is_connected() then return 'no host' end
    if frames > 0 then
      return string.format('sent %d frames\ntap = record', frames)
    end
    return 'tap = record'
  end
  local s = math.floor(frame.time.utc() - started)
  if s ~= shown_s or lost ~= shown_l then
    shown_s, shown_f, shown_l = s, frames, lost
  end
  local t = string.format('REC %d:%02d\n%d frames\n',
                          shown_s // 60, shown_s % 60, shown_f)
  return shown_l > 0 and (t .. shown_l .. ' lost') or (t .. 'tap = stop')
end

local function fps_key()
  local f = _M.host.setting('fps', 'max')
  return FPS[f] ~= nil and f or 'max'
end

local function cap_args()
  local q = _M.host.setting('quality', QUALITY)
  if not QUALITIES[q] then q = QUALITY end
  local sz = SIZES[_M.host.setting('resolution', '640')] or SIZES['640']
  return { quality = q, width = sz[1], height = sz[2] }
end

local function on_fail()
  pending = false
  lost = lost + 1
  pcall(D.wake)
end

-- Pipelined step (fps == 'max'): read ready JPEG into RAM, trigger the
-- next capture immediately on Halo's camera thread, then stream over BLE.
local function step_pipe()
  if not pending then
    pending = pcall(D.start_capture, cap_args())
    if not pending then on_fail() end
    return
  end
  local ok_r, ready = pcall(D.ready)
  if not ok_r then on_fail() return end
  if not ready then return end
  local ok_j, jpeg = pcall(D.take_jpeg)
  pending = pcall(D.start_capture, cap_args())
  if ok_j and jpeg and #jpeg > 0
     and send(string.char(PHOTO_FROM, FRAME))
     and pcall(D.send_jpeg, jpeg)
  then frames = frames + 1 else lost = lost + 1 end
  jpeg = nil
  collectgarbage('step')
end

local function shoot()
  local f = fps_key()
  _M.period = FPS[f]
  if f == 'max' and D.start_capture then step_pipe() return end
  pending = false
  if not send(string.char(PHOTO_FROM, FRAME)) then
    lost = lost + 1
    return
  end
  if pcall(D.capture_and_send, cap_args()) then frames = frames + 1
  else on_fail() end
end

local function begin()
  if not frame.bluetooth.is_connected() then return end
  pcall(D.wake)
  if not send(string.char(VIDEO, 1)) then return end
  started, frames, lost, pending = frame.time.utc(), 0, 0, false
  shown_s, shown_f, shown_l = -1, 0, 0
  _M.rec = true
  local f = fps_key()
  _M.period = FPS[f]
  if f == 'max' then
    if D.fast_link then pcall(D.fast_link, true) end
    if D.start_capture then pending = pcall(D.start_capture, cap_args()) end
  end
end

local function finish()
  if not started then return end
  send(string.char(VIDEO, 0))
  started, pending = nil, false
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
