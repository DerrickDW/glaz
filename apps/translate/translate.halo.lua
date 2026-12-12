-- translate.lua's part for Halo: PCM mic, glaz_cam sleep, centred text.
-- ASCII only.
local cam = require('glaz_cam')
local disp = frame.display
local D = {}

D.LEFT_X, D.TEXT_X = 0, 0
D.TOP_Y, D.ROW_H, D.ROWS = 62, 30, 3
D.STATUS_Y = D.TOP_Y + D.ROW_H * D.ROWS

local RGB = {
  WHITE = 0xFFFFFF, GREY = 0x9D9D9D, RED = 0xBE2633, YELLOW = 0xF7E26B,
  ORANGE = 0xEB8931, SKYBLUE = 0x31A2F2,
}
local SIZE, CX, R = 16, 128, 118

local function ascii(s)
  s = utf8.len(s) and string.gsub(s, utf8.charpattern, function(c)
    return #c > 1 and '?' or c
  end) or s
  return (string.gsub(s, '[^\32-\126]', '?'))
end

local function fit(y)
  local dy = math.abs((y + SIZE // 2) - 128)
  if dy >= R then return 0 end
  return math.floor(2 * math.sqrt(R * R - dy * dy) / SIZE)
end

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

function D.sleep_camera()
  cam.sleep()
end

function D.text(text, _x, y, color)
  text = ascii(text or '')
  local n = fit(y)
  if n < 1 then return end
  if #text > n then text = string.sub(text, 1, n) end
  disp.set_font(0, SIZE, 1)
  disp.text(text, CX - (#text * SIZE) // 2 + 1, math.floor(y),
            RGB[color or 'WHITE'] or RGB.WHITE)
end

return D
