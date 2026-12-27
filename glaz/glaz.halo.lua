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

-- Rows of 16 px text, 30 px apart, five of them around the middle where
-- the circle is widest; x is ignored (text is centred). The top and
-- bottom rows hold 11 characters, the middle ones 13 or 14 (fit()), so
-- notifications are wrapped at 11, and so is the text the phone wraps for
-- Halo (haloColumns in flutter-glaz/lib/frame/model.dart).
D.layout = {
  row_h = 30, top_y = 62, left_x = 0,
  visible_rows = 5, text_rows = 3,
  notice_chars = 11,
}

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

-- How many characters of size px fit on a line whose top is y, inside the
-- circle.
function D.fit(y, size)
  size = size or SIZE
  local d = math.max(math.abs(y - CY), math.abs(y + size - CY))
  if d >= R then return 0 end
  local half = math.sqrt(R * R - d * d)
  return math.max(math.floor((2 * half - 8) / size), 0)
end

-- Text on the row at y in a palette colour (name, nil for WHITE, or a
-- 0xRRGGBB number), cut to the circle there and centred; x is Frame's and
-- ignored. size: the font size, a row's if nil.
function D.text(s, _, y, color, size)
  size = size or SIZE
  s = ascii(s)
  local n = D.fit(y, size)
  if #s > n then s = string.sub(s, 1, n) end
  if s == '' then return end
  if type(color) ~= 'number' then color = RGB[color or 'WHITE'] end
  disp.set_font(0, size, 1)
  disp.text(s, CX - (#s * size) // 2 + 1, math.floor(y), color)
end

-- Behind the menu row at y under the cursor, whose text is s: a bar with
-- round ends in the accent at half its brightness, so WHITE reads on it,
-- as wide as the text and inside the ring (EDGE) at its height.
local BAR_H, EDGE = 26, 120
function D.cursor(s, y)
  local n = math.min(#ascii(s), D.fit(y))
  if n == 0 then return end
  local r = BAR_H // 2
  local top = math.floor(y) + SIZE // 2 - 1 - r
  local d = math.max(math.abs(top - CY), math.abs(top + BAR_H - CY))
  local half = math.sqrt(EDGE * EDGE - d * d) - r - 2
  local w = math.min(n * SIZE + 8, math.floor(2 * half))
  if w <= 0 then return end
  local x, c = CX - w // 2, (accent() >> 1) & 0x7F7F7F
  pcall(function()
    disp.rect(x, top, w, BAR_H, c, true)
    disp.circle(x, top + r, r, c, true)
    disp.circle(x + w, top + r, r, c, true)
  end)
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

-- The picture moved by the phone's glaz.pan_x and glaz.pan_y, each
-- -50..50 as set_pan takes them, for the wearer's eye. glaz.lua calls it
-- once D.pref is there and after every SETTINGS_SET.
function D.pan()
  local function at(k)
    return math.max(-50, math.min(50, math.floor(D.pref('glaz', k, 0, true))))
  end
  pcall(disp.set_pan, at('pan_x'), at('pan_y'))
end

-- The top bar: the clock and the battery in one centred line near the top
-- edge, the breadcrumb under it, and the icons side by side at the bottom.
-- Halo's bitmap() takes Frame's icons as they are, palette and all.
local STATUS_Y, CRUMB_Y = 26, 42
local ICON_X, BT_X, ICON_Y, ICON_W = 104, 136, 206, 16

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
-- with the AM or PM and both batteries under it, it sits 52 px above
-- the middle, where 40 px characters fit only 4 times (D.fit).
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

-- With the phone's battery (bar.phone, sent with the time; 255 when the
-- phone does not know it) each level is named, the glasses' first. A
-- 12-hour clock ('9:05 PM') has its AM or PM on a row under the time:
-- beside it, '12:05 PM' would not fit the circle.
local function draw_glance(bar)
  disp.clear()
  shown, away = true, false
  local phone = bar.phone
  if phone and phone > 100 then phone = nil end
  local time, half = string.match(bar.clock, '^(%S+) ?(%a*)')
  local y = CY - (GLANCE_SIZE + 12 + SIZE + (half ~= '' and SIZE + 4 or 0)
                  + (phone and SIZE + 8 or 0)) // 2
  D.text(time, 0, y, 'WHITE', GLANCE_SIZE)
  y = y + GLANCE_SIZE + 12
  if half ~= '' then
    D.text(half, 0, y - 8, 'WHITE')
    y = y + SIZE + 4
  end
  if bar.level then
    D.text((phone and 'glasses ' or '') .. bar.level .. '%', 0, y,
           bar.low and 'RED' or 'GREY')
  end
  if phone then
    D.text('phone ' .. phone .. '%', 0, y + SIZE + 8, 'GREY')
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
  D.text('<' .. word .. '>', 0, y, brackets)
  D.text(word, 0, y, color)
end

return D
