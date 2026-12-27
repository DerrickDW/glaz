-- bluetooth.lua's part for Halo: its lines for the round screen, whose
-- rows hold 11 to 14 characters (glaz.halo.lua, D.fit), five of them.
-- Its being here puts bluetooth on Halo (docs/DEVICES.md). ASCII only.
local D = {}

-- The link and what was heard as bluetooth.lua says them, glaz.halo.lua
-- wrapping each at its two spaces; of the MAC only its last two bytes,
-- 'MAC ..EE:FF': the whole of it, 17 characters, fits no row; 'MAC ?'
-- when the firmware would not say it.
function D.lines(link, heard, address)
  local tail = string.match(address, '%x%x:%x%x$')
  return link .. '\n' .. heard .. '\n' .. 'MAC ' .. (tail and '..' .. tail or '?')
end

return D
