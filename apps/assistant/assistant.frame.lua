-- assistant.lua's part for Frame: microphone + Frame display layout.
-- ASCII only.
local D = {}

D.LEFT_X, D.TEXT_X = 60, 88
D.TOP_Y, D.ROW_H, D.ROWS = 65, 55, 5   -- chats list
D.LOG_ROWS = 4                         -- open chat; status under them
D.STATUS_Y = D.TOP_Y + D.ROW_H * D.LOG_ROWS

function D.start_mic(bits, rate)
  frame.microphone.start({ sample_rate = rate, bit_depth = bits })
end

function D.read_mic(n)
  return frame.microphone.read(n)
end

function D.stop_mic()
  frame.microphone.stop()
end

function D.text(text, x, y, color)
  frame.display.text(text, x, y, { color = color })
end

return D
