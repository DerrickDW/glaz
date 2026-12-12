-- files.lua's part for Frame: list the root as '/'. ASCII only.
local D = {}

function D.listdir()
  return frame.file.listdir('/')
end

function D.open(name, mode)
  return frame.file.open(name, mode)
end

return D
