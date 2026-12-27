-- The apps the phone streams (docs/HALO.md, "Thin client"). ASCII only.
-- Halo's only: a part with no glaz_stream.lua (docs/DEVICES.md).
--
-- Halo's file system is 128 KB, its memory megabytes. So the small apps
-- live in files, and the big ones on the phone. Upload puts a stub in
-- place of each of those, name.lua, one line:
--
--   return require('glaz_stream')('translate', 'Translate')
--
-- so the menu lists it as any other, and opening it runs the stand-in
-- this gives. The stand-in asks the phone for the app piece by piece
-- (APP_FETCH), saying how far it got; each piece comes as a MODULE_CALL
-- to it, its arg CODE and the piece, under Halo's 4 KB receive buffer.
-- Once all are in, the app's files are held in memory ahead of the stub
-- (glaz_hold, glaz_boot.halo.lua), and the stand-in becomes the app until
-- it stops and they go. Nothing of it is in glaz.lua: Frame, which runs
-- glaz.lua too, has no memory to spare. Messages: docs/PROTOCOL.md,
-- "Streamed apps".
local APP_FETCH = 0x33  -- [0x33] .. '>I2' piece .. name: send me that piece
local CODE = '\0'       -- a MODULE_CALL arg that is a piece: CODE ..
                        -- '>I2I2' piece, pieces, then the piece
local WAIT = 10         -- seconds for a piece before giving up on it
local PERIOD = 0.05     -- the stand-in's tick while it loads

-- The stand-in for the app [name], labelled [label] in the menu.
return function(name, label)
  local M = { label = label, mode = 'app', period = PERIOD }
  local info = nil   -- what start() was given, for the app's
  local want = nil   -- while fetching: { parts, n, at }
  local why = nil    -- why it gave up

  -- Asks for piece i. The radio may still be busy with the last packet,
  -- so it is tried again briefly.
  local function ask(i)
    local packet = string.char(APP_FETCH) .. string.pack('>I2', i) .. name
    want.at = frame.time.utc()
    for _ = 1, 50 do
      if pcall(frame.bluetooth.send, packet) then return true end
      frame.sleep(0.01)
    end
    return false
  end

  local function fail(w)
    why, want = w, nil
  end

  -- The app in the stand-in's place: glaz.lua keeps the table it was
  -- given, so the stand-in's own fields go and the app's show through.
  -- Started as the stand-in was, with its arg; when it stops, its files
  -- go, and the memory they took.
  local function become(files)
    local function drop()
      for _, file in ipairs(files) do glaz_hold(file, nil) end
      collectgarbage('collect')
    end
    local ok, app = pcall(require, name)
    if not ok then
      drop()
      error(app, 0)
    end
    app.host = M.host
    for k in pairs(M) do M[k] = nil end
    function M.stop()
      local fine, e = true, nil
      if app.stop then fine, e = pcall(app.stop) end
      drop()
      if not fine then error(e, 0) end
    end
    setmetatable(M, { __index = app })
    if app.start then app.start(info) end
    if app.mode ~= 'app' then return app.run and app.run() end
    if app.tick then return app.tick() end
  end

  -- A piece: kept, and the next asked for; the last in, the app's files,
  -- each '>s1s4' name and text, are held and the stand-in becomes it:
  -- true and the app's first text. A piece out of turn is dropped. A
  -- count of 0: the phone has no such app.
  local function take(arg)
    local i, n, at = string.unpack('>I2I2', arg, 2)
    if i ~= #want.parts then return end
    if n == 0 then return fail('not on phone') end
    want.parts[i + 1] = string.sub(arg, at)
    want.n = n
    if i + 1 < n then
      if not ask(i + 1) then fail('needs phone') end
      return
    end
    local code = table.concat(want.parts)
    want = nil
    local files, pos = {}, 1
    while pos <= #code do
      local file, text
      file, text, pos = string.unpack('>s1s4', code, pos)
      files[#files + 1] = file
      glaz_hold(file, text)
    end
    return true, become(files)
  end

  function M.start(i)
    info, why = i, nil
    if not frame.bluetooth.is_connected() then return fail('needs phone') end
    want = { parts = {} }
    if not ask(0) then fail('needs phone') end
  end

  function M.tick()
    if want and frame.time.utc() - want.at > WAIT then fail('no answer') end
    if want then return 'loading ' .. #want.parts .. '/' .. (want.n or '?') end
    return why
  end

  -- the phone's pieces; anything else for the app before it is here goes
  function M.remote(arg)
    if want and #arg >= 5 and string.sub(arg, 1, 1) == CODE then
      local became, text = take(arg)
      if became then return text end
    end
    return M.tick()
  end

  -- loading keeps it on screen; a tap tries again once it gave up
  function M.busy() return want ~= nil end

  function M.on_tap()
    if not want then M.start(info) end
    return M.tick()
  end

  function M.stop()
    want = nil
  end

  return M
end
