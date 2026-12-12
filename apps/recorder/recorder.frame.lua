-- recorder.lua's part for Frame: microphone start/read/stop.
-- ASCII only.
local D = {}

function D.start_mic(bits, rate)
  frame.microphone.start({ sample_rate = rate, bit_depth = bits })
end

function D.read_mic(n)
  return frame.microphone.read(n)
end

function D.stop_mic()
  frame.microphone.stop()
end

return D
