-- Halo-only speaker helper: arm PCM/LC3 for host AUDIO RX writes
-- (GATT 7a230005, past the Lua VM) and play a short preset. ASCII only.
-- No glaz_speaker.lua: Frame has no speaker (docs/DEVICES.md).
local M = {}

function M.start_pcm(rate, volume)
  frame.speaker.start({
    encoder = 'pcm',
    sample_rate = rate or 16000,
    channels = 1,
    bit_depth = 16,
    volume = volume or 60,
  })
end

function M.start_lc3(rate, volume)
  frame.speaker.start({
    encoder = 'lc3',
    sample_rate = rate or 16000,
    channels = 1,
    duration = 1000,
    bitrate = 16000,
    volume = volume or 60,
  })
end

function M.stop()
  pcall(frame.speaker.stop)
end

-- Preset sfx (Brilliant sound docs); does not need AUDIO RX.
function M.sfx(name)
  return frame.sound.play_async(name or 'jump')
end

return M
