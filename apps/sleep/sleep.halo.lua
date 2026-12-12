-- sleep.lua's part for Halo: short lines for the round panel
-- (docs/DEVICES.md). ASCII only.
local D = {}

function D.idle()
  return 'none in bg'
end

function D.busy(name)
  return 'stop: ' .. name
end

function D.prompt(warning)
  return 'sleep now?\n' .. warning .. '\ntap = sleep'
end

return D
