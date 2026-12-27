-- glaz.lua's part for Halo (glaz_app.halo.lua on the glasses): the
-- screen, drawing, the top bar and file modes. glaz.lua takes it as
-- D. ASCII only. The parts are docs/DEVICES.md; Frame's is
-- glaz.frame.lua, with the same names. Not yet tried on a Halo.
--
-- Halo's display (docs/HALO.md): 256x256 and round, every call draws at
-- once and the panel keeps it (no show(), clear() empties it), colours
-- are 0xRRGGBB numbers, the font is Dogica, as wide as it is high, in
-- multiples of 8 px, printable ASCII only. So text is centred on its row
-- and cut to the circle's width there, and each screen starts cleared.
local disp = frame.display
local D = {}

local CX, CY, R = 128, 128, 118   -- the circle, inside its edge
local SIZE, SMALL = 16, 8         -- rows; the top bar
local BAR_H, EDGE = 26, 120
local STATUS_Y, CRUMB_Y = 26, 42
local ICON_X, BT_X, ICON_Y, ICON_W = 104, 136, 206, 16

-- Rows of 16 px text, 30 px apart, five of them around the middle where
-- the circle is widest; x is ignored (text is centred). The top and
-- bottom rows hold 11 characters, the middle ones 13 or 14 (fit()). Text
-- the glasses lay out is wrapped to each row's own width (D.wrap); the
-- text the phone wraps for Halo, whose lines scroll through every row, at
-- the narrowest, 11 (haloColumns in flutter-glaz/lib/frame/model.dart).
-- margin: the menu's cursor keeps a row from the top and bottom rows,
-- where a long label does not fit, but at the ends of a list.
D.layout = {
  row_h = 30, top_y = 62, left_x = 0,
  visible_rows = 5, text_rows = 3,
  notice_chars = 11, margin = 1,
}
local ROW_H, TOP_Y, ROWS = 30, 62, 5

-- Frame's palette by name (DawnBringer 16, as Frame's firmware sets it),
-- so the app's colours look the same here.
local RGB = {
  VOID = 0x000000, WHITE = 0xFFFFFF, GREY = 0x9D9D9D, RED = 0xBE2633,
  PINK = 0xE06F8B, DARKBROWN = 0x493C2B, BROWN = 0xA46422,
  ORANGE = 0xEB8931, YELLOW = 0xF7E26B, DARKGREEN = 0x2F484E,
  GREEN = 0x44891A, LIGHTGREEN = 0xA3CE27, NIGHTBLUE = 0x1B2632,
  SEABLUE = 0x005784, SKYBLUE = 0x31A2F2, CLOUDBLUE = 0xB2DCEF,
}
D.RGB = RGB

-- The accent, picked on the phone (glaz.accent, a palette name; phone:
-- More > Settings): the breadcrumb, the bar behind the cursor and the
-- ring at the edge (glaz.ring) are drawn in it. D.pref is glaz_host.lua's,
-- which glaz.lua hands in once the settings are read.
local function accent()
  local c = RGB[D.pref and D.pref('glaz', 'accent', 'SKYBLUE', true)]
  if not c or c == 0 then c = RGB.SKYBLUE end
  return c
end

-- The font has printable ASCII only: anything else becomes '?', one per
-- character, so lengths stay right.
local function ascii(s)
  s = utf8.len(s) and string.gsub(s, utf8.charpattern, function(c)
    return #c > 1 and '?' or c
  end) or s
  return (string.gsub(s, '[^\32-\126]', '?'))
end
D.ascii = ascii

-- How many px of a line whose top is y and h px high fit inside the
-- circle, less 4 px at either end.
local function chord(y, h)
  local d = math.max(math.abs(y - CY), math.abs(y + h - CY))
  if d >= R then return 0 end
  return math.max(math.floor(2 * math.sqrt(R * R - d * d) - 8), 0)
end

-- How many characters of Dogica size px fit on a line whose top is y.
function D.fit(y, size)
  size = size or SIZE
  return chord(y, size) // size
end

-- Fonts. The rows' text is in the font picked on the phone (glaz.font,
-- docs/HALO.md "Fonts"): 'clean_s' / 'clean' / 'clean_l', Noto Sans
-- 12 / 15 / 18 px, which the phone rasterises and sends with the code
-- that draws it (FONT, below; glaz_font.halo.lua); 'small', Dogica
-- 8 px, as Noa draws its answers; 'large', Dogica 16 px. Until the
-- phone's font is in, and with no phone since the app started, a clean
-- font is 'large'. The top bar and the clock of a press keep Dogica. A
-- font: h, its height; w(s), how wide s is in px, glyph by glyph;
-- draw(s, x, y, color).
local function dogica(size)
  return {
    h = size,
    w = function(s) return #s * size end,
    draw = function(s, x, y, color)
      disp.set_font(0, size, 1)
      disp.text(s, x, y, color)
    end,
  }
end
local LARGE, SMALL_FONT, CLEAN, clean_name = dogica(SIZE), dogica(SMALL), nil, nil
local sized = { [SIZE] = LARGE, [SMALL] = SMALL_FONT }
local function is_clean(f) return type(f) == 'string' and string.sub(f, 1, 5) == 'clean' end

-- The font the rows' text is drawn in now.
local function font()
  local f = D.pref and D.pref('glaz', 'font', 'clean', true)
  if f == 'small' then return SMALL_FONT end
  if is_clean(f) and CLEAN and clean_name == f then return CLEAN end
  return LARGE
end

-- The px of f a row at y holds, and how far below y the font's top is:
-- a smaller font sits in the middle of the row's 16 px.
local function room(f, y)
  local dy = (SIZE - f.h) // 2
  return chord(y + dy, f.h), dy
end
local function row_room(y) return (room(font(), y)) end

-- How many characters from the start of s are at most w px of f.
local function fits(f, s, w)
  local x = 0
  for i = 1, #s do
    x = x + f.w(string.sub(s, i, i))
    if x > w then return i - 1 end
  end
  return #s
end

-- A list's row as Frame's are written, '> ' before the one under the
-- cursor and '  ' before the rest, for a row w px of f wide: without
-- the blanks, text here being centred, and without the '> ' when the
-- row has no room for it, the cursor's bar (D.cursor) saying it too.
-- s is ASCII already.
local function bare(s, f, w)
  s = string.match(s, '^%s*(.-)%s*$')
  if f.w(s) > w and string.sub(s, 1, 2) == '> ' then s = string.sub(s, 3) end
  return s
end

-- Text on the row at y in a palette colour (name, nil for WHITE, or a
-- 0xRRGGBB number), centred; x is Frame's and ignored. size: Dogica of
-- that size; nil, the rows' font. A line longer than the circle is wide
-- there ends in '..': a cut shows. Text longer than a row goes through
-- D.wrap.
function D.text(s, _, y, color, size)
  local f, w, dy
  if size then
    f = sized[size]
    if not f then
      f = dogica(size)
      sized[size] = f
    end
    w, dy = chord(y, f.h), 0
  else
    f = font()
    w, dy = room(f, y)
  end
  s = bare(ascii(s), f, w)
  if f.w(s) > w then
    local keep = fits(f, s, w - f.w('..'))
    s = keep > 0 and string.sub(s, 1, keep) .. '..' or ''
  end
  if s == '' then return end
  if type(color) ~= 'number' then color = RGB[color or 'WHITE'] end
  f.draw(s, CX - f.w(s) // 2 + 1, math.floor(y) + dy, color)
end

-- The row's top: row r of the five, from 0.
local function row_y(r) return TOP_Y + ROW_H * r end

-- Text into lines, line i at most width(i) px of the rows' font: the
-- circle's width on the row it lands on. A line break in text starts a
-- new line. The modules part what a line says with two spaces ('0:05  tap =
-- check'): a line breaks there first, keeping each part whole, and
-- between words only in a part longer than a line, never around ' = ';
-- a word longer than its line goes on over the next, after a '-' if it
-- has one.
function D.wrap(text, width)
  local out, line, W = {}, '', font().w
  local function room() return width(#out + 1) end
  for para in string.gmatch(text, '[^\n]+') do
    for part in string.gmatch(ascii(para) .. '  ', '%s*(.-)  +') do
      if part == '' then
      elseif line ~= '' and W(line .. '  ' .. part) <= room() then
        line = line .. '  ' .. part
      else
        if line ~= '' then out[#out + 1], line = line, '' end
        for word in string.gmatch(string.gsub(part, ' = ', '\1=\1'), '%S+') do
          word = string.gsub(word, '\1', ' ')   -- 'tap = ask' stays whole
          repeat
            local w, done = room(), true
            if line == '' and W(word) > w then
              -- after a '-' in it if there is one: '0.8.12-', 'emulator'
              local n = math.max(fits(font(), word, w), 1)
              local cut = string.match(string.sub(word, 1, n), '^.*%-()') or n + 1
              if cut <= 2 then cut = n + 1 end
              out[#out + 1] = string.sub(word, 1, cut - 1)
              word, done = string.sub(word, cut), false
            elseif line == '' then
              line = word
            elseif W(line .. ' ' .. word) <= w then
              line = line .. ' ' .. word
            else
              out[#out + 1], line, done = line, '', false
            end
          until done or word == ''
        end
      end
    end
    if line ~= '' then out[#out + 1], line = line, '' end
  end
  return out
end

-- A status line at row y, wrapped over that row and the next, or over
-- rows of them ('listening 5s  tap = ask' is 'listening 5s', 'tap =
-- ask'); what still does not fit ends in '..'. For the modules that draw
-- for themselves (Assistant, Factchecker, Translate), through glaz_screen.
function D.status(s, y, color, rows)
  rows = rows or 2
  local lines = D.wrap(s, function(i) return row_room(y + ROW_H * (i - 1)) end)
  if #lines > rows then lines[rows] = table.concat(lines, ' ', rows) end
  for i = 1, math.min(#lines, rows) do
    D.text(lines[i], 0, y + ROW_H * (i - 1), color)
  end
end

-- Behind the menu row at y under the cursor, whose text is s: a bar with
-- round ends in the accent at half its brightness, so WHITE reads on it,
-- as wide as the text and inside the ring (EDGE) at its height.
function D.cursor(s, y)
  local f = font()
  local w0 = room(f, y)
  local n = math.min(f.w(bare(ascii(s), f, w0)), w0)
  if n == 0 then return end
  local r = BAR_H // 2
  local top = math.floor(y) + SIZE // 2 - 1 - r
  local d = math.max(math.abs(top - CY), math.abs(top + BAR_H - CY))
  if d >= EDGE then return end
  local half = math.sqrt(EDGE * EDGE - d * d) - r - 2
  local w = math.min(n + 8, math.floor(2 * half))
  if w <= 0 then return end
  local x, c = CX - w // 2, (accent() >> 1) & 0x7F7F7F
  pcall(function()
    disp.rect(x, top, w, BAR_H, c, true)
    disp.circle(x, top + r, r, c, true)
    disp.circle(x + w, top + r, r, c, true)
  end)
end

-- A module's text (glaz.lua's render): its lines from row first (from 0),
-- rows of them. Each is wrapped to the rows it lands on; text that needs
-- more rows starts higher, up to the first row under the top bar, and
-- past all five the last ends in '..'. A list's rows ('> ', '  ') stay a
-- row each, as the module counts them, the cursor's on its bar.
-- A list item too long for its row of w px without its last parts, as
-- the module parts them with two spaces ('about.lua  749 B' is
-- 'about.lua'), before it is cut.
local function shorten(item, w)
  local mark, body, W = string.sub(item, 1, 2), string.sub(item, 3), font().w
  while W(body) > w do
    local head = string.match(body, '^(.*%S)%s%s')
    if not head then break end
    body = head
  end
  return mark .. body
end

function D.rows(text, first, rows)
  local last = first + rows - 1
  local lines
  for start = first, 0, -1 do
    lines = {}
    for line in string.gmatch(text, '[^\n]+') do
      local item = string.match(line, '^[> ] ')
      if item then
        lines[#lines + 1] = { line, item == '> ' }   -- [2]: a list item
      else
        for _, l in ipairs(D.wrap(line, function(i)
          return row_room(row_y(start + #lines + i - 1))
        end)) do
          lines[#lines + 1] = { l }
        end
      end
    end
    first = start
    if #lines <= last - start + 1 then break end
  end
  local shown = math.min(#lines, last - first + 1)
  for i = 1, shown do
    local l, y = lines[i], row_y(first + i - 1)
    local s = l[2] ~= nil and shorten(l[1], row_room(y)) or l[1]
    if i == shown and #lines > i then
      local f = font()
      s = string.sub(s, 1, fits(f, s, row_room(y) - f.w('..'))) .. '..'
    end
    if l[2] then D.cursor(s, y) end
    D.text(s, 0, y, 'WHITE')
  end
end

-- A notification over everything (glaz.lua's render): its title in
-- YELLOW, then its text, wrapped to the five rows' widths, a page of
-- five rows at a time. age: seconds since it came. Each page stays as
-- Noa holds one, 1.5 s and 60 ms a character, 3 to 7 s. Returns when the
-- next page is due, nil on the last, and how long all of them take, both
-- in seconds from its coming: glaz.lua draws it again then, and keeps it
-- up that long at least.
local function dwell(chars)
  return math.max(3, math.min(7, 1.5 + 0.06 * chars))
end

function D.notice(title, text, age)
  local lines, n = {}, 0
  local function width(i) return row_room(row_y((n + i - 1) % ROWS)) end
  for _, part in ipairs({ { title, 'YELLOW' }, { text, 'WHITE' } }) do
    for _, l in ipairs(D.wrap(part[1], width)) do
      n = n + 1
      lines[n] = { l, part[2] }
    end
  end
  local t, page, due = 0, nil, nil
  for p = 0, (n - 1) // ROWS do
    local chars = 0
    for i = p * ROWS + 1, math.min(n, p * ROWS + ROWS) do
      chars = chars + #lines[i][1]
    end
    t = t + dwell(chars)
    if not page and (age < t or p == (n - 1) // ROWS) then
      page = p
      if p < (n - 1) // ROWS then due = t end
    end
  end
  for r = 0, ROWS - 1 do
    local l = lines[(page or 0) * ROWS + r + 1]
    if l then D.text(l[1], 0, row_y(r), l[2]) end
  end
  return due, t
end

-- Drawn already: nothing to put on the screen.
function D.show() end

-- What the screen is, for the button (D.taps, D.idle): shown, something
-- drawn; away, blank with the app idling (D.idle); lit, the panel on for
-- the clock of a press while away (glance), off again with it. want: a
-- press asked for that clock; held: utc() of a tap held back while away,
-- in case a press follows it (the press's knock); glance_at, glance_until:
-- when that clock came, and when it goes.
local shown, away, lit, want, held = true, false, false, false, nil
local glance_at, glance_until = -1, nil

-- A screen begins: the panel keeps what was drawn, so it is cleared; with
-- glaz.ring on, a thin ring in the accent goes round it, just outside
-- the text's circle.
function D.begin()
  disp.clear()
  shown, away, want, held, glance_until = true, false, false, nil, nil
  if D.pref and D.pref('glaz', 'ring', 'off', true) == 'on' then
    pcall(disp.circle, CX, CY, EDGE, accent(), false)
  end
end

function D.blank()
  disp.clear()
  shown = false
  if lit then
    lit = false
    pcall(disp.power_save, true)
  end
end

-- The panel on or off (power_save keeps what is drawn).
function D.power(on)
  pcall(disp.power_save, not on)
end

-- The phone's font (docs/PROTOCOL.md, "Halo's font"), asked for piece by
-- piece (FONT_GET) while glaz.font is 'clean' and it is not here; each
-- piece comes as FONT, '>I2I2' piece and pieces, then its bytes. All in:
-- '>s2' the code that draws it (glaz_font.halo.lua), then the glyphs
-- (scripts/halo_font.py), about 4 KB, and the code given them is CLEAN.
-- Every SETTINGS_SET asks again for the piece next wanted, the phone
-- sending them on each connect; a piece out of turn, or twice, is
-- dropped. fresh: the screen is to be drawn again, in the new font or
-- another (D.fresh).
local FONT, FONT_GET = 0x31, 0x35
local fetch, fresh, font_was, scale_was = nil, false, nil, nil   -- fetch: { name, parts }
local pan_x_was, pan_y_was = nil, nil

local function ask_font(i)
  local packet = string.char(FONT_GET) .. string.pack('>I2', i)
  for _ = 1, 50 do   -- the radio may still be busy with the last packet
    if pcall(frame.bluetooth.send, packet) then return true end
    frame.sleep(0.01)
  end
  fetch = nil
end

-- FONT's parser (data.min.lua): nothing is kept for glaz.lua
local function take_font(block)
  if not fetch or #block < 4 then return end
  local i, n = string.unpack('>I2I2', block)
  if i ~= #fetch.parts then return end
  if n == 0 then fetch = nil return end   -- the phone has none
  fetch.parts[i + 1] = string.sub(block, 5)
  if i + 1 < n then ask_font(i + 1) return end
  local want = fetch.name
  local ok, f = pcall(function(blob)
    local code, at = string.unpack('>s2', blob)
    return load(code, '=glaz_font', 't')()(string.sub(blob, at), disp)
  end, table.concat(fetch.parts))
  fetch = nil
  if ok and f then CLEAN, clean_name, fresh = f, want, true end
end

-- The screen is to be drawn again (glaz.lua asks after each message).
function D.fresh()
  local f = fresh
  fresh = false
  return f
end

-- The settings from the phone (glaz.lua calls it once D.pref is there
-- and after every SETTINGS_SET): the picture moved by glaz.pan_x and
-- glaz.pan_y, each -50..50 as set_pan takes them, for the wearer's eye;
-- the HUD's safe-area scale (glaz.scale, 75..100%); the font, and its
-- glyphs asked for.
function D.settings()
  local function at(k)
    return math.max(-50, math.min(50, math.floor(D.pref('glaz', k, 0, true))))
  end
  -- set_pan writes two NVS records in /lfs/settings (shared with BLE bonds):
  -- call it only when the offset actually differs from Halo's current pan.
  local px, py = at('pan_x'), at('pan_y')
  if pan_x_was == nil then
    local ok, cx, cy = pcall(disp.get_pan)
    if ok and type(cx) == 'number' and type(cy) == 'number' then
      pan_x_was, pan_y_was = cx, cy
    end
  end
  if px ~= pan_x_was or py ~= pan_y_was then
    pcall(disp.set_pan, px, py)
    pan_x_was, pan_y_was = px, py
  end
  local sc = math.max(75, math.min(100, math.floor(D.pref('glaz', 'scale', 100, true))))
  if sc ~= scale_was then
    if scale_was then fresh = true end
    scale_was = sc
    local s = sc / 100
    R = math.floor(118 * s)
    EDGE = R + 2
    ROW_H = math.max(22, math.floor(30 * s + 0.5))
    BAR_H = math.min(26, ROW_H - 2)
    TOP_Y = CY - 2 * ROW_H - 6
    STATUS_Y = CY - math.floor((CY - 26) * s)
    CRUMB_Y = CY - math.floor((CY - 42) * s)
    ICON_Y = CY + math.floor((206 - CY) * s)
    D.layout.row_h, D.layout.top_y = ROW_H, TOP_Y
  end
  -- glaz.lua's table: require('data.min') here would be a second copy,
  -- and take the link's messages from glaz.lua's
  D.parsers[FONT] = take_font
  local f = D.pref('glaz', 'font', 'clean', true)
  if font_was and f ~= font_was then fresh = true end
  font_was = f
  if is_clean(f) and clean_name ~= f then
    CLEAN, clean_name = nil, nil
    if fetch and fetch.name ~= f then fetch = nil end
    if frame.bluetooth.is_connected() then
      fetch = fetch or { name = f, parts = {} }
      ask_font(#fetch.parts)
    end
  end
end

-- The top bar: the clock and the battery in one centred line near the top
-- edge, the breadcrumb under it, and the icons side by side at the bottom.
-- Halo's bitmap() takes Frame's icons as they are, palette and all.

-- guarded: a bad bitmap call must not take the screen down
local function icon(x, pick)
  pcall(disp.bitmap, x, ICON_Y, ICON_W, 2, pick[1], pick[2])
end

-- The battery level's colour: RED when low (glaz.lua's BATTERY_LOW),
-- YELLOW up to BATTERY_MID percent, LIGHTGREEN above.
local BATTERY_MID = 40

-- bar: as in glaz.frame.lua's D.top_bar. The clock and the level are one
-- line, centred, each in its colour: the font is as wide as it is high,
-- so where the level starts is a count of characters. A 12-hour clock
-- goes without its AM or PM here, as on a phone's status bar.
function D.top_bar(bar)
  local clock = string.match(bar.clock, '%S+')
  if bar.level then
    local level = bar.level .. '%'
    local x = CX - ((#clock + 2 + #level) * SMALL) // 2 + 1
    disp.set_font(0, SMALL, 1)
    disp.text(clock, x, STATUS_Y, RGB.GREY)
    disp.text(level, x + (#clock + 2) * SMALL, STATUS_Y,
              bar.low and RGB.RED or bar.level <= BATTERY_MID and RGB.YELLOW
              or RGB.LIGHTGREEN)
  else
    D.text(clock, 0, STATUS_Y, 'GREY', SMALL)
  end
  D.text(bar.path(D.fit(CRUMB_Y, SMALL)), 0, CRUMB_Y, accent(), SMALL)
  if bar.icon then icon(ICON_X, bar.icon) end
  icon(BT_X, bar.link)
end

-- What a module may have left on: the camera and the microphone.
function D.release_hardware()
  pcall(function() frame.camera.power_save(true) end)
  pcall(function() frame.microphone.stop() end)
end

-- Taps: the firmware counts them and says the gesture whole, 'single',
-- 'double' or 'triple' (gesture; see tap_gesture in glaz.lua). The temple
-- button does the same, single = 1 tap and double = 2, but long is the
-- remote's Menu button: three that show or hide the menu, not sleep.
local TAPS = { single = 1, double = 2, triple = 3 }
local on_tap = nil   -- the callback, wired again after standby
local on_button = nil
local fire = nil     -- glaz.lua's gesture(n)
local stirred = nil  -- the last input: 'tap', or the press, 'single' ...

-- The clock of a press: the time large in the middle, the battery under
-- it, and the phone's. bar: clock, level (percent or nil), low, phone
-- (percent or nil). The time is 5 characters at most ('12:59', '23:59');
-- with the AM or PM and the batteries' row under it, it sits 40 px above
-- the middle, where five 40 px characters would come within 9 px of the
-- circle's edge.
local GLANCE_SIZE = 32
local GLANCE = 5         -- seconds it stays up
-- The firmware says a press is a single one only once no second press
-- can follow, and a press knocks the arm, which can come as a tap first
-- or after: input this close to the press is the same press.
local ECHO = 0.6         -- seconds
local SETTLE = 0.8       -- seconds after waking for the press to come

local function wire_input()
  if on_tap then pcall(frame.imu.tap_callback, on_tap) end
  if on_button then
    pcall(frame.button.single, on_button.single)
    pcall(frame.button.double, on_button.double)
    pcall(frame.button.long, on_button.long)
  end
end

-- Away (the screen blank, the app idling): a single press asks for the
-- clock (D.idle) and is not a tap, which would open the last module; a
-- single tap waits ECHO for a press it may be the knock of. On the clock,
-- a tap or a press is one as on the blank screen: the last module, or the
-- menu. Asleep, D.sleep decides.
function D.taps(_, gesture)
  fire = gesture
  on_tap = function(kind)
    local n = TAPS[kind]
    if not n then return end
    stirred = 'tap'
    local now = frame.time.utc()
    if now - glance_at < ECHO then return end   -- the press's knock
    if away and n == 1 then
      held = now
      return
    end
    gesture(n)
  end
  local function press(kind, n, menu)
    return function()
      stirred = kind
      if away and n == 1 then
        want, held = true, nil
        return
      end
      gesture(n, menu)
    end
  end
  on_button = {
    single = press('single', 1),
    double = press('double', 2),
    long = press('long', 3, true),
  }
  wire_input()
end

-- The glasses and the phone, before their levels on the clock of a press:
-- 16x16, 1 bit, as the top bar's icons (glaz.lua). Each is drawn with
-- its level's colour as its palette: Halo's own palette is not Frame's,
-- its GREY darker than the text's.
local ICON_GLASSES = '\x00\x00\x00\x00\x00\x00\x00\x00\xFF\xFF\xFF\xFF' ..
                     '\xC6\x63\xC6\x63\xC6\x63\xC6\x63\x7C\x3E\x38\x1C' ..
                     '\x00\x00\x00\x00\x00\x00\x00\x00'
local ICON_PHONE   = '\x00\x00\x0F\xF0\x0F\xF0\x0C\x30\x0C\x30\x0C\x30' ..
                     '\x0C\x30\x0C\x30\x0C\x30\x0C\x30\x0C\x30\x0C\x30' ..
                     '\x0F\xF0\x0E\x70\x0F\xF0\x00\x00'
local ICON_GAP = 4   -- px between an icon and its level

-- With the phone's battery (bar.phone, sent with the time; 255 when the
-- phone does not know it) both levels share a row, each after its icon,
-- the glasses' first: '[] 85%  [] 72%', at most 184 px with two '100%',
-- which the row's chord holds even under a 12-hour clock's AM or PM.
-- Without it the glasses' level is alone and needs no icon. A 12-hour
-- clock ('9:05 PM') has its AM or PM on a row under the time: beside
-- it, '12:05 PM' would not fit the circle.
local function draw_glance(bar)
  disp.clear()
  shown, away = true, false
  local phone = bar.phone
  if phone and phone > 100 then phone = nil end
  local time, half = string.match(bar.clock, '^(%S+) ?(%a*)')
  -- shrink the clock from 32 to 24 px when HUD scale narrows the circle
  local gsize = chord(CY - 36, GLANCE_SIZE) >= 5 * GLANCE_SIZE
                and GLANCE_SIZE or 24
  local y = CY - (gsize + 12 + SIZE
                  + (half ~= '' and SIZE + 4 or 0)) // 2
  D.text(time, 0, y, 'WHITE', gsize)
  y = y + gsize + 12
  if half ~= '' then
    D.text(half, 0, y - 8, 'WHITE', SIZE)
    y = y + SIZE + 4
  end
  if not phone then
    if bar.level then
      D.text(bar.level .. '%', 0, y, bar.low and 'RED' or 'GREY', SIZE)
    end
    return
  end
  local levels = { { ICON_PHONE, phone .. '%' } }
  if bar.level then
    table.insert(levels, 1, { ICON_GLASSES, bar.level .. '%', bar.low })
  end
  local bsize, gap = SIZE, SIZE
  local function row_w(sz, gp)
    local w = gp * (#levels - 1)
    for _, l in ipairs(levels) do w = w + ICON_W + ICON_GAP + #l[2] * sz end
    return w
  end
  local width = row_w(bsize, gap)
  local avail = chord(y, SIZE)
  if width > avail then
    gap = 8
    width = row_w(bsize, gap)
  end
  if width > avail then
    bsize = SMALL
    width = row_w(bsize, gap)
  end
  local x = CX - width // 2
  local ty = y + (ICON_W - bsize) // 2
  disp.set_font(0, bsize, 1)
  for _, l in ipairs(levels) do
    local color = l[3] and RGB.RED or RGB.GREY
    pcall(disp.bitmap, x, y, ICON_W, 2, 0, l[1],
          { palette_data = string.pack('>I3I3', 0, color) })
    x = x + ICON_W + ICON_GAP
    disp.text(l[2], x, ty, color)
    x = x + #l[2] * bsize + gap
  end
end

-- The loop's wait while nothing is on screen (glaz.lua, IDLE): the clock
-- a press asked for, up for GLANCE seconds; a held tap that no press
-- followed, as the tap it was. status: glaz.lua's status_bar.
function D.idle(period, status)
  local now = frame.time.utc()
  if want then
    want, lit = false, true
    glance_at, glance_until = now, now + GLANCE
    pcall(disp.power_save, false)
    draw_glance(status())
  elseif glance_until and now >= glance_until then
    glance_until = nil
    D.blank()
  elseif held and now - held >= ECHO then
    held = nil
    fire(1)
  end
  away = not shown
  frame.sleep(period)
end

-- Asleep: the clock up for GLANCE seconds; true once it is over with no
-- input, false when a tap or another press wakes the glasses. Input
-- within ECHO is the press that brought it.
local function glance(status)
  local woke = frame.time.utc()
  D.power(true)
  draw_glance(status())
  stirred = nil
  while frame.time.utc() < woke + GLANCE do
    local s = stirred
    stirred = nil
    if s and frame.time.utc() >= woke + ECHO then return false end
    frame.sleep(0.05)
  end
  disp.clear()
  D.power(false)
  return true
end

-- Sleep that a tap wakes from: standby() keeps Bluetooth and returns on a
-- tap, the button or sound. sleep() would drop Bluetooth, and only the
-- button would wake the glasses. Tap and button callbacks are set again
-- after it: Santos (docs/HALO.md) found taps gone after waking from standby.
-- The firmware hands what woke them to its callback too (lua_button.c,
-- lua_imu.c): a press comes once the button knows it is a single one,
-- so up to SETTLE after a tap of its knock. A single press only shows the
-- clock (glance; status() gives the top bar's clock, level and low), then
-- back to standby; a tap or a press while it shows wakes them. A double
-- or long press, a tap, sound or the phone wake them at once.
function D.sleep(status)
  away, want, held = false, false, nil
  repeat
    stirred = nil
    frame.standby()
    wire_input()
    local ok, source = pcall(frame.wakeup_source)
    local button = ok and source == 'button'
    if button or ok and source == 'imu' then
      local t = frame.time.utc() + SETTLE
      while (stirred == nil or stirred == 'tap') and frame.time.utc() < t do
        frame.sleep(0.05)
      end
    end
    local s = stirred
    local single = s == 'single' or button and (s == nil or s == 'tap')
  until not (single and status and glance(status))
end

-- '<name>' centred, the brackets in a second colour: one width for every
-- character, so the word drawn alone, centred too, lands inside them.
function D.splash(word, color, brackets)
  disp.clear()   -- over whatever was drawn: a notification, say
  shown, away = true, false
  local y = CY - SIZE // 2
  D.text('<' .. word .. '>', 0, y, brackets, SIZE)
  D.text(word, 0, y, color, SIZE)
end

-- The screen for the modules' Halo parts that draw for themselves
-- (assistant.halo.lua ...): one layout of text for all of them.
glaz_screen = D

return D
