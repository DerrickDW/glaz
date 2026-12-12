-- recorder.lua's part for Halo: PCM mic with encoder (Brilliant Halo Lua
-- docs). read() is non-blocking and may return '' when empty.
-- ASCII only.
local D = {}

function D.start_mic(bits, rate)
  frame.microphone.start({
    encoder = 'pcm',
    sample_rate = rate,
    bit_depth = bits,
    channels = 1,
  })
end

function D.read_mic(n)
  local s = frame.microphone.read(n)
  if s == nil or s == '' then return nil end
  return s
end

function D.stop_mic()
  frame.microphone.stop()
end

return D
