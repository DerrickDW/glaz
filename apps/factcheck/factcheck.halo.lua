-- factcheck.lua's part for Halo: PCM mic + centred text on the round panel.
-- ASCII only.
local D = {}

-- Three fact rows plus a bottom status; Halo's text band is five rows.
local S = glaz_screen
local L = S and S.layout
D.LEFT_X, D.TEXT_X = 0, 0
D.TOP_Y, D.ROW_H, D.ROWS = L and L.top_y or 62, L and L.row_h or 30, 3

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

-- Text as glaz.halo.lua lays it on the round screen (glaz_screen): a row
-- centred, ending in '..' when the circle is narrower there; the status
-- wrapped over its row and the free one under it; the cursor a bar
-- behind its row's text.
D.text = S.text
function D.status(text, _x, y, color, rows) S.status(text, y, color, rows) end
function D.cursor(text, y) S.cursor(text, y) end

return D
