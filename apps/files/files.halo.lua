-- files.lua's part for Halo: files live under /lfs; list '.' so the
-- firmware's relative paths match what Upload wrote (docs/HALO.md).
-- ASCII only.
local D = {}

function D.listdir()
  return frame.file.listdir('.')
end

function D.open(name, mode)
  return frame.file.open(name, mode)
end

return D
