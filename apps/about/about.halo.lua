-- about.lua's part for Halo: its lines for the round screen, whose text
-- rows hold 14, 13 and 11 characters (glaz.halo.lua, D.fit), so that the
-- name, the version and the author are shown whole. Its being here puts
-- about on Halo (docs/DEVICES.md). ASCII only.
local D = {}

-- The name on its own row, 'v<version>' on the next, and 'by' with the
-- author's last name on the shortest: 'monkey-glaz', 'v0.48.0',
-- 'by Vasiljev'.
function D.lines(name, version, author)
  local last = string.match(author, '(%S+)$') or author
  return name .. '\n' .. 'v' .. version .. '\n' .. 'by ' .. last
end

return D
