-- timeseries.lua's part for Frame: camera.min capture + auto exposure.
-- ASCII only.
local camera = require('camera.min')
local D = {}

function D.wake()
  frame.camera.power_save(false)
end

function D.sleep()
  frame.camera.power_save(true)
end

function D.warmup_step()
  camera.run_auto_exposure()
end

function D.capture_and_send(args)
  camera.capture_and_send(args)
end

return D
