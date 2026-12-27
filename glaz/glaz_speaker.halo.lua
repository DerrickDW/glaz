-- Halo-only speaker helper: arm PCM/LC3 for host AUDIO RX writes
-- (GATT 7a230005, past the Lua VM) and play a short preset. ASCII only.
-- No glaz_speaker.lua: Frame has no speaker (docs/DEVICES.md).
--
-- LE Audio takes the speaker from Lua whenever the phone enables a sink
-- stream, even one that then fails, and the Lua stream stays dead until
-- started again (ble_audio.c, audio_datapath_claim). Android retries a
-- failing stream every half second or so, which cut the Assistant's speech
-- after half a word. So while a stream of ours plays, LE Audio's speaker
-- direction is made unavailable, and Halo refuses new streams
-- (frame.bluetooth.le_audio, firmware 0.8.28); stop() makes it available
-- again.
local M = {}

-- Kept across require()s, which may load the file again each time: cfg the
-- stream started, for restart(); was LE Audio's speaker before it, true,
-- false, nil unknown.
glaz_speaker_state = glaz_speaker_state or {}
local S = glaz_speaker_state

local function lea(arg)
  local f = frame.bluetooth and frame.bluetooth.le_audio
  if not f then return nil end
  local ok, st = pcall(f, arg)
  if ok and type(st) == 'table' then return st end
  return nil
end

local function lea_off()
  if S.was ~= nil then return end
  local st = lea()
  if not st then return end
  S.was = st.speaker
  if S.was then lea({ speaker = false }) end
end

local function lea_back()
  -- unknown (the app started again since): back on, as Halo boots
  if S.was ~= false then lea({ speaker = true }) end
  S.was = nil
end

local function start(c)
  lea_off()
  local ok, err = pcall(frame.speaker.start, c)
  if not ok then
    lea_back()
    error(err, 0)
  end
  S.cfg = c
  pcall(frame.speaker.stats, true)
end

function M.start_pcm(rate, volume)
  start({
    encoder = 'pcm',
    sample_rate = rate or 16000,
    channels = 1,
    bit_depth = 16,
    volume = volume or 60,
  })
end

function M.start_lc3(rate, volume)
  start({
    encoder = 'lc3',
    sample_rate = rate or 16000,
    channels = 1,
    duration = 1000,
    bitrate = 16000,
    volume = volume or 60,
  })
end

-- What the speaker played since the stream started, and what it could not
-- (taken by LE Audio, or asleep), in bytes: 'played failed', '' unknown.
function M.played()
  local ok, s = pcall(frame.speaker.stats)
  if not ok or type(s) ~= 'table' then return '' end
  return (s.pcm_bytes or 0) .. ' ' .. (s.pcm_bytes_failed or 0)
end

-- The stream started again, what was buffered for it thrown away: after
-- the speaker was taken. Returns what it had played, in bytes, for the
-- phone to go on from there.
function M.restart()
  local ok, s = pcall(frame.speaker.stats)
  local played = ok and type(s) == 'table' and s.pcm_bytes or 0
  local c = S.cfg
  pcall(frame.speaker.stop)   -- flushes the audio still buffered
  if c then start(c) end
  return played
end

function M.stop()
  pcall(frame.speaker.stop)
  S.cfg = nil
  lea_back()
end

-- Preset sfx (Brilliant sound docs); does not need AUDIO RX.
function M.sfx(name)
  return frame.sound.play_async(name or 'jump')
end

return M
