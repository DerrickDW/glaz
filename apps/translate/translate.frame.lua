-- translate.lua's part for Frame: microphone, camera power, display.
-- ASCII only.
local D = {}

D.LEFT_X, D.TEXT_X = 60, 88
D.TOP_Y, D.ROW_H, D.ROWS = 65, 55, 4
D.STATUS_Y = D.TOP_Y + D.ROW_H * D.ROWS

function D.start_mic(bits, rate)
  frame.microphone.start({ sample_rate = rate, bit_depth = bits })
end

function D.read_mic(n)
  return frame.microphone.read(n)
end

function D.stop_mic()
  frame.microphone.stop()
end

function D.sleep_camera()
  frame.camera.power_save(true)
end

function D.text(text, x, y, color)
  frame.display.text(text, x, y, { color = color })
end

return D
