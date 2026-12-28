"""glaz itself on each pair of glasses: start, the menu, gestures, sleep,
the phone's services, the host's break and the restart after a crash
(glaz/; docs/PROTOCOL.md). The modules have tests of their own,
test_<module>.py.
"""
import struct

import pytest

from glasses import (APP_START, APP_STOP, CLOCK_SET, Glasses, LUA_EVAL, NOW,
                     LUA_RESULT, MENU_CLOSE, MENU_CURSOR, MENU_LEVEL,
                     MENU_OPEN, MENU_SELECT, STATUS, STATUS_GET)
from sandbox import modules, stage


# ---------------------------------------------------------------- upload

@pytest.mark.parametrize("device", ["frame", "halo"])
def test_uploads_only_the_glasses_own_files(tmp_path, device):
    other = "halo" if device == "frame" else "frame"
    files = stage(tmp_path, device)
    assert "main.lua" in files and "glaz_app.lua" in files
    assert f"glaz_app.{device}.lua" in files
    assert not [f for f in files if f".{other}." in f]
    # glaz_boot's own part is main.lua, not a file of its own
    assert f"glaz_boot.{device}.lua" not in files
    for m in modules(device):
        assert f"{m}.lua" in files or f"{m}.{device}.lua" in files


def test_frame_has_every_module_and_halo_only_its_own(tmp_path):
    frame, halo = set(modules("frame")), set(modules("halo"))
    assert "reader" in frame and "reader" not in halo
    assert "video" in halo and "video" not in frame     # Halo's only
    assert halo - {"video"} <= frame
    assert "about" in halo


# ---------------------------------------------------------------- start

def test_starts_without_errors(glasses):
    glasses.advance(1)
    glasses.assert_ok()
    assert "monkey-glaz" in glasses.screen_text()   # the splash
    assert glasses.lit() > 0
    glasses.screenshot("splash")


def test_frame_starts_with_the_room_it_has_on_the_glasses(frame):
    # Frame runs out at about 134 KB and glaz starts at about 92 KB
    # (docs/FRAME.md): the emulator's HEAP leaves an app the room it has
    # there once its code is in, which costs twice as much here (HEAP).
    # When this fails, the app's start moved: measure HEAP again.
    from frame_emulator import HEAP
    mem = [l for l in frame.lines if l.startswith("mem ")]
    start = int(mem[0].split()[1])
    assert 46 <= HEAP // 1024 - start <= 58, (start, HEAP // 1024)


def test_the_splash_goes_by_itself(glasses):
    glasses.advance(5)
    assert "glaz" not in glasses.screen_text()
    glasses.assert_ok()


def test_answers_status_with_battery_and_version(glasses):
    glasses.emu.set_battery_level(42) if glasses.device == "halo" else \
        setattr(glasses.emu, "battery", 42)
    glasses.advance(11)                          # a battery sample
    glasses.clear_sent()
    glasses.send(STATUS_GET, b"\x00")
    status = glasses.sent(STATUS)
    assert status, glasses.sent()
    # the mean of the samples since the start: 85% then 42%
    assert 42 <= status[-1][1] < 85 or status[-1][1] == 255
    glasses.assert_ok()


def test_the_clock_shows_the_phones_time(glasses):
    glasses.tap(2)
    assert "13:37" in glasses.screen_text()      # 11:37 UTC, UTC+2
    glasses.send(CLOCK_SET, struct.pack(">Ih", NOW + 3 * 3600, 0))
    glasses.advance(1.5)
    assert "14:37" in glasses.screen_text()


def test_a_12_hour_clock_in_the_top_bar_has_no_pm(glasses):
    glasses.set_clock(twelve=True)                # 13:37 there
    glasses.tap(2)
    text = glasses.screen_text()
    assert "1:37" in text and "13:37" not in text
    assert "PM" not in text                       # the status bar's way
    glasses.screenshot("menu-12h")
    glasses.set_clock()                           # and back to 24 h
    glasses.advance(1.5)
    assert "13:37" in glasses.screen_text()
    glasses.assert_ok()


# ---------------------------------------------------------------- the menu

def test_a_double_tap_opens_the_menu(glasses):
    glasses.advance(4)
    glasses.tap(2)
    text = glasses.screen_text()
    for label in ("Apps", "Sensors", "Settings", "Info"):
        assert label in text
    assert glasses.sent(MENU_OPEN)
    glasses.screenshot("menu")
    glasses.assert_ok()


def test_tilting_moves_the_cursor(glasses):
    glasses.tap(2)
    glasses.clear_sent()
    glasses.tilt(1)
    assert "> Sensors" in glasses.screen_text()
    assert glasses.sent(MENU_CURSOR)
    glasses.tilt(-1)
    assert "> Apps" in glasses.screen_text()


def test_the_remote_moves_the_cursor_too(glasses):
    glasses.tap(2)
    glasses.remote(2, 1)
    assert "> Sensors" in glasses.screen_text()
    glasses.remote(2, 255)
    assert "> Apps" in glasses.screen_text()


def test_a_tap_goes_into_a_submenu_and_a_double_tap_back(glasses):
    glasses.tap(2)
    glasses.tilt(1)                              # Sensors
    glasses.clear_sent()
    glasses.tap(1)
    text = glasses.screen_text()
    assert "Menu > Sensors" in text and "Battery" in text
    assert glasses.sent(MENU_LEVEL)
    glasses.screenshot("menu-sensors")
    glasses.tap(2)
    assert "> Sensors" in glasses.screen_text()
    assert "Menu > Sensors" not in glasses.screen_text()
    glasses.assert_ok()


def test_picking_an_app_starts_it_and_a_double_tap_ends_it(glasses):
    glasses.tap(2)
    glasses.tap(1)                               # Apps
    glasses.clear_sent()
    glasses.tap(1)                               # its first app
    assert glasses.sent(MENU_SELECT) or glasses.sent(APP_START)
    glasses.advance(1)
    glasses.tap(2)                               # back
    glasses.advance(1)
    glasses.assert_ok()


def test_the_menu_hides_after_a_while(glasses):
    glasses.tap(2)
    glasses.clear_sent()
    glasses.advance(11)
    assert "Apps" not in glasses.screen_text()
    assert glasses.sent(MENU_CLOSE)


def test_the_phone_opens_an_app(glasses):
    glasses.clear_sent()
    glasses.open_app("about")
    assert glasses.sent(APP_START)
    assert "glaz" in glasses.screen_text().lower()
    glasses.assert_ok()


def test_an_unknown_app_is_ignored(glasses):
    glasses.open_app("no-such-app")
    glasses.advance(1)
    glasses.assert_ok()


# ---------------------------------------------------------------- colour

SKYBLUE, PINK = (0x31, 0xA2, 0xF2), (0xE0, 0x6F, 0x8B)


def halved(rgb):
    return tuple(c >> 1 for c in rgb)


def halo_menu(tmp_path, level=85, settings=None):
    """Halo's menu, the battery at level, the phone's settings sent."""
    g = Glasses("halo", tmp_path / "halo")
    g.emu.set_battery_level(level)
    g.start()
    g.set_clock()
    if settings:
        g.settings(settings)
    g.advance(4)
    g.tap(2)
    return g


def color_of(g, text):
    return next(t.color for t in g.texts() if t.text == text)


def pixels(g, rgb, outside=0):
    """How many pixels are rgb, those at least outside px from the centre."""
    img = g.image()
    return sum(1 for y in range(img.height) for x in range(img.width)
               if img.getpixel((x, y)) == rgb
               and (x - 128) ** 2 + (y - 128) ** 2 >= outside ** 2)


def test_halo_draws_the_cursor_on_a_bar_in_the_accent(tmp_path):
    g = halo_menu(tmp_path)
    assert color_of(g, "Menu") == 0x31A2F2       # the breadcrumb: SKYBLUE
    assert color_of(g, "> Apps >") == 0xFFFFFF   # WHITE, on the bar
    assert pixels(g, halved(SKYBLUE)) > 1500     # the bar, half as bright
    assert pixels(g, SKYBLUE, outside=119) == 0  # no ring unless asked
    g.tilt(1)                                    # the bar goes with it
    assert color_of(g, "> Sensors >") == 0xFFFFFF
    assert pixels(g, halved(SKYBLUE)) > 1500
    g.screenshot("menu-accent")
    g.assert_ok()
    g.stop()


def test_halo_takes_the_accent_and_the_ring_from_the_phone(tmp_path):
    g = halo_menu(tmp_path, settings={"glaz.accent": "PINK",
                                      "glaz.ring": "on"})
    assert color_of(g, "Menu") == 0xE06F8B
    assert pixels(g, halved(PINK)) > 1500
    assert pixels(g, halved(SKYBLUE)) == 0
    assert pixels(g, PINK, outside=119) > 500    # the ring at the edge
    g.screenshot("menu-accent-ring")
    g.settings({"glaz.accent": "SKYBLUE", "glaz.ring": "off"})
    g.tilt(1)                                    # the next screen has them
    assert pixels(g, PINK) == 0
    assert color_of(g, "Menu") == 0x31A2F2
    g.assert_ok()
    g.stop()


@pytest.mark.parametrize("accent", ["NOSUCH", "VOID", ""])
def test_halo_falls_back_to_sky_blue_for_an_accent_it_cannot_draw(
        tmp_path, accent):
    g = halo_menu(tmp_path, settings={"glaz.accent": accent})
    assert color_of(g, "Menu") == 0x31A2F2
    assert pixels(g, halved(SKYBLUE)) > 1500
    g.assert_ok()
    g.stop()


@pytest.mark.parametrize("level, color", [
    (85, 0xA3CE27),                              # LIGHTGREEN
    (41, 0xA3CE27),
    (40, 0xF7E26B),                              # YELLOW
    (16, 0xF7E26B),
    (15, 0xBE2633),                              # RED: BATTERY_LOW
])
def test_halo_colours_the_battery_by_its_level(tmp_path, level, color):
    g = halo_menu(tmp_path, level=level)
    assert color_of(g, f"{level}%") == color
    assert color_of(g, "13:37") == 0x9D9D9D      # the clock stays GREY
    g.assert_ok()
    g.stop()


def test_frame_keeps_its_colours(frame):
    frame.settings({"glaz.accent": "PINK", "glaz.ring": "on"})
    frame.advance(4)
    frame.tap(2)
    colors = {t.text: t.color for t in frame.texts()}
    assert colors["Menu"] == "SKYBLUE"
    assert colors["> Apps >"] == "WHITE"
    frame.assert_ok()


# ---------------------------------------------------------------- fonts
# Halo's text font (glaz.font; docs/HALO.md, "Fonts"): clean, the phone's,
# drawn as bitmaps, so no text is recorded for it; small, Dogica 8 px, in
# the middle of its 16 px row; large, Dogica 16 px.

ROWS_Y = [62 + 30 * r for r in range(5)]


def row_texts(g):
    """The strings drawn on the five rows, and how far below its row's top
    each is."""
    return [(t.text, t.y - max(y for y in ROWS_Y if y <= t.y))
            for t in sorted(g.texts(), key=lambda t: t.y) if t.y >= 62]


def outside_circle(g, top=62, bottom=200):
    """Lit pixels between top and bottom, outside the text's circle."""
    img = g.image()
    return [(x, y) for y in range(top, bottom) for x in range(img.width)
            if sum(img.getpixel((x, y))) > 60
            and (x - 128) ** 2 + (y - 128) ** 2 > 119 ** 2]


def test_halo_draws_its_rows_in_the_phone_s_font(tmp_path):
    g = halo_menu(tmp_path)
    assert ("> Apps >", 0) in row_texts(g)       # Dogica 16 until it comes
    g.font("clean")
    # drawn again in it, unasked: the rows are bitmaps now
    assert row_texts(g) == []
    assert "Menu" in g.screen_text()             # the top bar keeps Dogica
    # smoothed: a third and two thirds of the text's colour at its edges,
    # the cursor's row WHITE, the others GREY
    for c in (0xFF, 0xAA, 0x55, 0x9D, 0x68, 0x34):
        assert pixels(g, (c, c, c)) > 40, hex(c)
    assert pixels(g, halved(SKYBLUE)) > 1000     # the cursor's bar, under it
    g.screenshot("font-clean")
    g.tilt(1)                                    # and every screen after
    assert row_texts(g) == []
    g.assert_ok()
    g.stop()


def test_halo_asks_for_the_font_piece_by_piece(tmp_path):
    from glasses import FONT_GET, FONT_PIECE, HALO_FONT
    g = halo_menu(tmp_path)
    g.font("clean")
    pieces = -(-len(HALO_FONT) // FONT_PIECE)
    assert pieces >= 2                           # each under 4 KB
    g.font("small")
    g.font("clean")                              # kept: not asked again
    assert not g.sent(FONT_GET)
    assert row_texts(g) == []
    g.assert_ok()
    g.stop()


def test_halo_draws_small_text_in_the_middle_of_its_row(tmp_path):
    g = halo_menu(tmp_path)
    g.font("small")
    shown = row_texts(g)
    assert ("> Apps >", 4) in shown
    assert all(dy == 4 for _, dy in shown), shown
    g.screenshot("font-small")
    g.font("large")                              # and back, unasked
    assert ("> Apps >", 0) in row_texts(g)
    g.assert_ok()
    g.stop()


def test_halo_without_the_phone_s_font_draws_large(tmp_path):
    g = halo_menu(tmp_path)
    g.font("clean", serve=False)                 # asked for, never sent
    assert ("> Apps >", 0) in row_texts(g)
    g.tilt(1)
    assert ("> Sensors >", 0) in row_texts(g)
    g.assert_ok()
    g.stop()


def test_halo_a_font_it_cannot_read_leaves_it_on_large(tmp_path, monkeypatch):
    import glasses
    blob = bytearray(glasses.HALO_FONT)
    at = 2 + struct.unpack(">H", blob[:2])[0]
    blob[at] = 9                                 # a version it does not know
    monkeypatch.setattr(glasses, "HALO_FONT", bytes(blob))
    g = halo_menu(tmp_path)
    g.font("clean")
    assert ("> Apps >", 0) in row_texts(g)
    g.assert_ok()
    g.stop()


@pytest.mark.parametrize("name", ["clean", "small", "large"])
def test_halo_wraps_a_long_notification_inside_the_circle(tmp_path, name):
    g = halo_menu(tmp_path)
    g.font(name)
    g.notify("Messages", "Derrick",
             "lorem ipsum dolor sit amet consectetur adipiscing elit sed "
             "do eiusmod tempor incididunt ut labore")
    g.advance(0.5)
    assert outside_circle(g) == []
    if name != "clean":
        dy = 4 if name == "small" else 0
        assert all(d == dy for _, d in row_texts(g))
        assert not any(t.endswith("..") for t, _ in row_texts(g))
    g.screenshot(f"font-{name}-notification")
    g.assert_ok()
    g.stop()


def test_frame_has_one_font(frame):
    from glasses import FONT_GET
    frame.advance(4)
    frame.tap(2)
    before = frame.screen_text()
    frame.font("clean")
    assert not frame.sent(FONT_GET)
    frame.font("small")
    frame.tilt(1)
    frame.tilt(-1)
    assert frame.screen_text() == before
    frame.assert_ok()


def test_halo_switches_clean_font_sizes(tmp_path):
    from glasses import FONT_GET
    g = halo_menu(tmp_path)
    g.font("clean_s")
    assert row_texts(g) == []
    small_lit = pixels(g, (0xFF, 0xFF, 0xFF))
    g.font("clean_l")
    assert row_texts(g) == []
    large_lit = pixels(g, (0xFF, 0xFF, 0xFF))
    assert large_lit > small_lit                 # 18 px inks more than 12 px
    g.font("clean_l")                            # same size: not asked again
    assert not g.sent(FONT_GET)
    g.assert_ok()
    g.stop()


def test_halo_hud_scale_shrinks_circle_bounds(tmp_path):
    g = halo_menu(tmp_path)
    g.settings({"glaz.scale": "80", "glaz.font": "large"})
    g.advance(0.2)
    g.notify("Messages", "Derrick",
             "lorem ipsum dolor sit amet consectetur adipiscing elit")
    g.advance(0.5)
    # 80% of 118 px radius = 94 px: no lit pixels past radius 96
    img = g.image()
    far = [(x, y) for y in range(60, 200) for x in range(img.width)
           if sum(img.getpixel((x, y))) > 60
           and (x - 128) ** 2 + (y - 128) ** 2 > 96 ** 2]
    assert far == []
    g.assert_ok()
    g.stop()


def test_halo_menu_rows_follow_hud_scale(tmp_path):
    g = halo_menu(tmp_path)
    g.settings({"glaz.scale": "80", "glaz.font": "large"})
    g.advance(0.3)
    texts = g.texts()
    crumb = next(t for t in texts if "Menu" in t.text)
    items = [t for t in texts if "Apps" in t.text or "Sensors" in t.text]
    assert len(items) == 2
    # At 80% scale: CRUMB_Y = 60 (ends at 68), TOP_Y = 74, ROW_H = 24
    assert items[0].y >= crumb.y + 8 + 4, (crumb, items)
    assert items[1].y - items[0].y == 24, items
    g.assert_ok()
    g.stop()


def test_halo_splash_does_not_truncate_with_hud_scale(tmp_path):
    g = halo_menu(tmp_path)
    g.settings({"glaz.scale": "80"})
    g.advance(0.2)
    g.stop()
    # Reboot with persisted glaz.scale=80: splash steps down to 8 px
    # so '<monkey-glaz>' and 'monkey-glaz' both draw untruncated.
    g = Glasses("halo", tmp_path / "halo")
    g.start()
    g.advance(0.2)
    shown = [t.text for t in g.texts()]
    assert "<monkey-glaz>" in shown, shown
    assert "monkey-glaz" in shown, shown
    g.assert_ok()
    g.stop()


def test_halo_glance_clock_shows_time_with_clean_font_and_hud_scale(tmp_path):
    g = halo_menu(tmp_path)
    g.font("clean")
    g.set_clock(phone=72, twelve=True)
    g.settings({"glaz.scale": "80", "glaz.font": "clean"})
    g.advance(12)                                # menu times out -> away
    g.button("single")
    shown = g.screen_text()
    assert "1:37" in shown, shown                # Dogica clock, not Clean/cut
    assert "PM" in shown, shown
    assert "72%" in shown, shown
    g.assert_ok()
    g.stop()


# ---------------------------------------------------------------- sleep

def test_a_triple_tap_sleeps_and_a_tap_wakes(glasses):
    glasses.tap(2)
    glasses.tap(3, settle=3.0)
    glasses.advance(3)
    assert glasses.running()                     # asleep, not ended
    glasses.tap(1, settle=2.0)
    if glasses.device == "frame":               # a reset, then the app
        assert glasses.until("Frame app is running", since=1)
    glasses.advance(2)
    glasses.screenshot("woken")
    glasses.assert_ok()


def walk(g, steps, gap=0.5):
    """Steps that knock the frame like taps, one every gap seconds."""
    for i in range(steps):
        g.emu.tap()
        g.advance(gap)


def test_frame_does_not_sleep_while_walking(frame):
    frame.open_app("stopwatch")
    walk(frame, 12)
    frame.advance(2)
    assert not frame.emu.asleep
    assert frame.emu.boots == 1                  # nor slept and woke again
    assert "Stopwatch" in frame.screen_text()
    frame.assert_ok()


def test_frame_three_steps_after_more_do_not_sleep(frame):
    # a run that ends: still more than three, and three right after it
    frame.open_app("stopwatch")
    walk(frame, 5, gap=0.4)
    frame.tap(3, settle=2.0)                     # 0.4 s after the last step
    assert not frame.emu.asleep
    assert frame.emu.boots == 1
    frame.assert_ok()


def test_frame_three_taps_after_stillness_still_sleep(frame):
    frame.open_app("stopwatch")
    walk(frame, 6)
    frame.advance(1.5)                           # stillness, then three taps
    frame.tap(3, settle=3.0)
    assert frame.emu.asleep
    frame.assert_ok()


def test_frame_wakes_from_a_triple_tap_to_the_last_app(frame):
    frame.open_app("stopwatch")
    frame.tap(3, settle=3.0)
    frame.advance(2)
    assert frame.emu.boots == 1
    frame.tap(1, settle=2.0)
    assert frame.emu.boots == 2                  # waking is a reset
    assert frame.until("Frame app is running", since=2)
    frame.advance(1)
    text = frame.screen_text()
    assert "monkey-glaz" not in text             # no banner after a wake
    assert "Stopwatch" in text                   # where it was
    frame.assert_ok()


def test_frame_wakes_from_idle_sleep_to_the_last_app(frame):
    frame.open_app("stopwatch")
    frame.tap(2)                                 # left, not running
    frame.emu.connected = False                  # the phone goes
    frame.advance(100)                           # SLEEP_AFTER, LINK_GRACE
    assert not frame.emu.display.powered
    frame.tap(1, settle=2.0)
    assert frame.emu.boots == 2
    frame.advance(1)
    assert "Stopwatch" in frame.screen_text()
    frame.assert_ok()


def test_idle_without_a_phone_frame_sleeps(frame):
    frame.emu.connected = False
    frame.advance(100)                           # SLEEP_AFTER, LINK_GRACE
    assert frame.emu.asleep
    assert not frame.emu.display.powered
    frame.assert_ok()


def test_with_a_phone_frame_stays_awake(frame):
    frame.advance(100)
    assert not frame.emu.asleep
    assert frame.emu.boots == 1


def asleep_halo(halo):
    """Halo put to sleep by three taps, with nothing on screen."""
    halo.tap(3, settle=3.0)
    halo.advance(3)
    assert halo.asleep and halo.running()


def test_halo_a_press_while_asleep_shows_the_clock(halo):
    asleep_halo(halo)
    halo.button("single")
    text = halo.screen_text()
    assert "13:37" in text and "%" in text
    assert "Apps" not in text                    # not one tap: no menu
    halo.screenshot("asleep-clock")
    halo.advance(6)                              # the clock goes by itself
    assert halo.asleep and halo.running()
    halo.button("single")                        # and comes again
    assert "13:37" in halo.screen_text()
    halo.assert_ok()


def test_halo_a_tap_on_the_clock_wakes_it(halo):
    asleep_halo(halo)
    halo.button("single")
    halo.advance(1)
    halo.tap(1)
    halo.advance(1)
    text = halo.screen_text()
    assert "Apps" in text                        # the menu at the root
    halo.advance(6)
    assert not halo.asleep
    halo.assert_ok()


def test_halo_a_second_press_on_the_clock_wakes_it(halo):
    # the firmware hands the waking press to button.single as well
    # (halo_sandbox.py): that one is not a second press
    asleep_halo(halo)
    halo.button("single")
    halo.advance(1)
    assert "13:37" in halo.screen_text()
    assert "Apps" not in halo.screen_text()
    halo.button("single")                        # a press of its own
    halo.advance(1)
    assert "Apps" in halo.screen_text()
    halo.assert_ok()


def test_halo_a_press_that_knocks_first_still_shows_the_clock(halo):
    # the press knocks the arm: a tap wakes Halo, the press comes once the
    # button knows it was a single one
    asleep_halo(halo)
    halo.emu.inject_imu_tap("single")
    halo.emu.settle()
    halo.advance(0.4)
    halo.button("single")
    halo.advance(1)
    text = halo.screen_text()
    assert "13:37" in text and "Apps" not in text
    halo.advance(6)
    assert halo.asleep and halo.running()
    halo.assert_ok()


def test_halo_a_double_press_while_asleep_wakes_it_at_once(halo):
    asleep_halo(halo)
    halo.button("double")
    halo.advance(1)
    assert "Apps" in halo.screen_text()
    assert "13:37" in halo.screen_text()         # in the top bar
    halo.assert_ok()


def test_halo_a_tap_while_asleep_still_wakes_it(halo):
    asleep_halo(halo)
    halo.tap(1)
    halo.advance(1)
    assert "Apps" in halo.screen_text()
    halo.assert_ok()


# ------------------------------------------------- the blank screen, away

def away_halo(halo):
    """Halo awake with the phone, About shown and gone by itself: the
    screen blank, About the last app."""
    halo.open_app("about")
    halo.advance(6)                              # INFO_TIMEOUT
    assert not halo.screen_text() and halo.lit() == 0


def test_halo_a_press_on_the_blank_screen_shows_the_clock(halo):
    away_halo(halo)
    halo.button("single")
    text = halo.screen_text()
    assert "13:37" in text and "%" in text
    assert "glaz" not in text.lower()            # not About again
    halo.screenshot("away-clock")
    halo.advance(6)                              # the clock goes by itself
    assert not halo.screen_text() and halo.lit() == 0
    halo.assert_ok()


def test_halo_a_press_on_that_clock_opens_the_last_app(halo):
    away_halo(halo)
    halo.button("single")
    halo.advance(1)
    halo.button("single")
    halo.advance(1)
    assert "glaz" in halo.screen_text().lower()  # About, as a tap would
    halo.assert_ok()


def test_halo_the_knock_of_a_press_on_the_blank_screen_is_no_tap(halo):
    away_halo(halo)
    halo.emu.inject_imu_tap("single")            # the knock, then the press
    halo.emu.settle()
    halo.advance(0.3)
    halo.button("single")
    halo.emu.inject_imu_tap("single")            # and a knock after it
    halo.emu.settle()
    halo.advance(1)
    text = halo.screen_text()
    assert "13:37" in text and "glaz" not in text.lower()
    halo.assert_ok()


def test_halo_a_tap_on_the_blank_screen_still_opens_the_last_app(halo):
    away_halo(halo)
    halo.tap(1)
    halo.advance(0.5)
    assert "glaz" in halo.screen_text().lower()
    halo.assert_ok()


def test_halo_the_clock_of_a_press_shows_the_phone_battery(halo):
    halo.set_clock(phone=72)
    away_halo(halo)
    halo.button("single")
    text = halo.screen_text()
    assert "13:37" in text
    assert text.split("\n")[1:] == ["85%", "72%"], text   # one row
    halo.screenshot("away-clock-phone")
    halo.set_clock(phone=71)                     # it changed: sent again
    halo.advance(6)
    halo.button("single")
    assert halo.screen_text().split("\n")[-1] == "71%"
    halo.assert_ok()


# The levels' row on a 24-hour clock: the glasses' icon, then the phone's
# after '85%' and a blank (glaz.halo.lua, draw_glance); bitmap(), like
# text(), draws one pixel up and left of its x and y.
GLASSES_ICON, PHONE_ICON = (51, 141), (135, 141)
GREY, RED = (0x9D, 0x9D, 0x9D), (0xBE, 0x26, 0x33)


def icon_pixels(g, at, rgb):
    """How many pixels of the 16x16 icon at at are rgb."""
    img, (x0, y0) = g.image(), at
    return sum(1 for y in range(y0, y0 + 16) for x in range(x0, x0 + 16)
               if img.getpixel((x, y)) == rgb)


def test_halo_the_clock_of_a_press_draws_an_icon_before_each_level(halo):
    halo.set_clock(phone=72)
    away_halo(halo)
    halo.button("single")
    assert icon_pixels(halo, GLASSES_ICON, GREY) == 80   # its set bits
    assert icon_pixels(halo, PHONE_ICON, GREY) == 74
    halo.assert_ok()


def test_halo_the_glasses_icon_is_red_with_their_level(tmp_path):
    g = Glasses("halo", tmp_path / "halo")
    g.emu.set_battery_level(15)                  # BATTERY_LOW
    g.start()
    g.set_clock(phone=72)
    away_halo(g)
    g.button("single")
    assert color_of(g, "15%") == 0xBE2633
    assert icon_pixels(g, GLASSES_ICON, RED) == 80
    assert icon_pixels(g, PHONE_ICON, GREY) == 74
    g.assert_ok()
    g.stop()


def test_halo_asleep_the_clock_shows_the_phone_battery_too(halo):
    halo.set_clock(phone=72)
    asleep_halo(halo)
    halo.button("single")
    assert halo.screen_text().split("\n")[-2:] == ["85%", "72%"]
    halo.assert_ok()


def test_halo_without_the_phone_battery_the_clock_is_as_it_was(halo):
    away_halo(halo)                              # an older phone: 6 bytes
    halo.button("single")
    text = halo.screen_text()
    assert "85%" in text and "phone" not in text and "glasses" not in text
    assert icon_pixels(halo, GLASSES_ICON, GREY) == 0    # nor an icon
    halo.assert_ok()


def test_halo_the_clock_of_a_press_in_12_hours_has_its_pm_under_it(halo):
    halo.set_clock(phone=72, twelve=True)
    away_halo(halo)
    halo.button("single")
    lines = halo.screen_text().split("\n")
    assert lines == ["1:37", "PM", "85%", "72%"], lines
    halo.screenshot("away-clock-12h")
    halo.assert_ok()


@pytest.mark.parametrize("hour, shown", [(0, "12:37 AM"), (11, "11:37 AM"),
                                         (12, "12:37 PM"), (23, "11:37 PM")])
def test_halo_a_12_hour_clock_turns_at_noon_and_midnight(halo, hour, shown):
    halo.set_clock(unix=NOW - 11 * 3600 + hour * 3600, zone_minutes=0,
                   twelve=True)                   # NOW is 11:37 UTC
    away_halo(halo)
    halo.button("single")
    assert " ".join(halo.screen_text().split("\n")[:2]) == shown
    halo.assert_ok()


# The widest the clock of a press gets: five digits, under them its AM or
# PM and both batteries, which push the time up where the circle is
# narrower. Every pixel stays MARGIN inside the circle the text is cut to
# (R in glaz.halo.lua), so the time is never cut, nor at the panel's edge.
R, MARGIN = 118, 12


@pytest.mark.parametrize("hour, minute, twelve, shown", [
    (12, 59, True, ["12:59", "PM"]), (11, 3, True, ["11:03", "AM"]),
    (23, 59, False, ["23:59"]), (0, 0, False, ["00:00"])])
def test_halo_the_clock_of_a_press_is_never_cut(halo, hour, minute, twelve,
                                               shown):
    halo.set_clock(unix=NOW - (11 * 60 + 37) * 60 + (hour * 60 + minute) * 60,
                   zone_minutes=0, phone=72, twelve=twelve)
    away_halo(halo)
    halo.button("single")
    img = halo.screenshot(f"away-clock-widest-{hour:02d}{minute:02d}"
                          f"{'-12h' if twelve else ''}")
    lines = halo.screen_text().split("\n")
    assert lines == shown + ["85%", "72%"], lines
    far = max(((x - 127.5) ** 2 + (y - 127.5) ** 2) ** 0.5
              for x in range(img.width) for y in range(img.height)
              if img.getpixel((x, y)) != (0, 0, 0))
    assert far <= R - MARGIN, far
    halo.assert_ok()


def test_halo_12_hours_without_the_phone_battery_names_no_phone(halo):
    halo.set_clock(twelve=True)                   # its byte: 255, not known
    away_halo(halo)
    halo.button("single")
    text = halo.screen_text()
    assert "1:37" in text and "PM" in text
    assert "85%" in text and "phone" not in text and "255" not in text
    halo.assert_ok()


def test_halo_asleep_the_clock_is_in_12_hours_too(halo):
    halo.set_clock(twelve=True)
    asleep_halo(halo)
    halo.button("single")
    text = halo.screen_text()
    assert "1:37" in text and "PM" in text and "13:37" not in text
    halo.assert_ok()


def test_frame_takes_the_phone_battery_and_shows_nothing_of_it(frame):
    frame.set_clock(phone=72)
    frame.tap(2)
    assert "Apps" in frame.screen_text()
    assert "72" not in frame.screen_text()
    frame.assert_ok()


def test_halo_a_double_press_on_the_blank_screen_opens_the_menu(halo):
    away_halo(halo)
    halo.button("double")
    halo.advance(1)
    assert "Apps" in halo.screen_text()
    halo.assert_ok()


# ------------------------------------- the long press: the menu, not sleep

def test_halo_a_long_press_shows_the_menu_and_hides_it(halo):
    away_halo(halo)
    halo.button("long")
    halo.advance(1)
    assert "Apps" in halo.screen_text()
    halo.button("long")                          # the remote's Menu button
    halo.advance(3)
    assert not halo.screen_text()                # away, not asleep
    assert halo.emu.standbys == 0 and halo.running()
    halo.assert_ok()


def test_halo_a_long_press_in_a_module_opens_its_menu(halo):
    halo.open_app("uptime")
    halo.advance(1)
    halo.button("long")
    halo.advance(3)
    text = halo.screen_text()
    assert "Info" in text and "About" in text    # Uptime's level
    assert halo.emu.standbys == 0
    halo.assert_ok()


def test_halo_three_taps_still_sleep(halo):
    halo.open_app("uptime")
    halo.advance(1)
    halo.tap(3, settle=3.0)
    halo.advance(3)
    assert halo.emu.standbys == 1 and halo.running()
    halo.assert_ok()


def test_halo_a_long_press_while_asleep_wakes_it(halo):
    asleep_halo(halo)
    halo.button("long")
    halo.advance(1)
    assert "Apps" in halo.screen_text()          # nothing was launched
    assert not halo.asleep
    halo.assert_ok()


# --------------------------------------------- input keeps the screen up

def test_a_tap_keeps_an_info_module_up(glasses):
    glasses.open_app("about")
    glasses.advance(3)
    glasses.tap(1)                               # About has no on_tap
    glasses.advance(3)                           # past INFO_TIMEOUT from
    assert "glaz" in glasses.screen_text().lower()   # its start
    glasses.advance(6)
    assert not glasses.screen_text()             # then it goes
    glasses.assert_ok()


def test_a_held_tilt_keeps_the_menu_up(glasses):
    glasses.tap(2)
    glasses.advance(8)
    glasses.set_direction(roll=-20.0)            # tilted, and held there
    glasses.advance(5)                           # past MENU_TIMEOUT
    assert "Apps" in glasses.screen_text()
    glasses.advance(10)
    assert "Apps" not in glasses.screen_text()   # then it goes
    glasses.set_direction(0.0)
    glasses.assert_ok()


# ---------------------------------------------------------------- notices

def test_a_notification_pops_up_and_goes(glasses):
    glasses.advance(4)
    glasses.notify("Chat", "Ann", "lunch at 13:37?")
    text = glasses.screen_text()
    assert "Ann" in text or "Chat" in text
    glasses.screenshot("notification")
    glasses.advance(6)
    assert "Ann" not in glasses.screen_text()
    glasses.assert_ok()


def test_a_tap_dismisses_a_notification(glasses):
    glasses.advance(4)
    glasses.notify("Chat", "Ann", "hi")
    glasses.tap(1)
    assert "Ann" not in glasses.screen_text()


def test_frame_a_taps_bounce_does_not_dismiss_a_later_notification(frame):
    frame.open_app("stopwatch")                  # the loop at its quickest
    frame.emu.tap()                              # a tap, then
    frame.advance(0.01)
    frame.notify("Chat", "Ann", "hi")            # a notice right after it
    frame.emu.tap()                              # and the tap's rebound
    frame.advance(1)
    assert "Ann" in frame.screen_text()          # the tap was not on it


# ---------------------------------------------------------------- console

def test_the_phones_lua_console_runs_lua(glasses):
    glasses.clear_sent()
    glasses.send(LUA_EVAL, b"\x07return 100 + 37")
    glasses.advance(0.5)
    results = glasses.joined(LUA_RESULT)
    assert results and results[-1][0] == 7
    assert b"137" in results[-1][1]
    glasses.assert_ok()


# ---------------------------------------------------------------- break

def test_the_hosts_break_stops_the_app_cleanly(glasses):
    glasses.tap(2)
    glasses.emu.break_signal()
    glasses.advance(1)
    assert not glasses.running()
    assert not any("restarting" in l for l in glasses.lines)


def test_frame_restarts_after_a_crash(tmp_path):
    g = Glasses("frame", tmp_path)
    # an app whose module fails at once: the boot loader restarts it
    (tmp_path / "about.lua").write_text(
        "local _M = {label = 'About'}\n"
        "function _M.run() error('boom 137') end\nreturn _M\n")
    g.start()
    g.set_clock()
    g.open_app("about")
    g.advance(2)
    assert g.running()
    g.stop()


# ---------------------------------------------------------------- more
# What the tests above leave out: the menu as the upload leaves it, the
# last module's file, long notifications, a long level, the menu after a
# timeout, a module's draw() and tick() going wrong, and a development
# host's stay_awake.

def lua(g, code: str):
    """Lua run on the glasses, as the phone's console runs it."""
    g.clear_sent()
    g.send(LUA_EVAL, b"\x07" + code.encode())
    g.advance(0.2)
    result = g.joined(LUA_RESULT)[-1][1]
    assert result.startswith(b"+"), result


def without(device, tmp_path, *names, files=None):
    """glaz started on glasses whose upload left these modules out, with
    files of the test's own (name -> text) in their place."""
    g = Glasses(device, tmp_path / device)
    for name in names:
        for p in g.sandbox.glob(f"{name}.*lua"):
            p.unlink()
    for name, text in (files or {}).items():
        (g.sandbox / name).write_text(text)
    g.start()
    g.set_clock()
    return g


def rows(g, top_y: int) -> list[str]:
    """The strings on the screen under the top bar, top to bottom."""
    return [t.text for t in sorted(g.texts(), key=lambda t: (t.y, t.x))
            if t.y >= top_y]


LAYOUT = {"frame": (65, 55), "halo": (62, 30)}   # top_y, row_h (the parts)


@pytest.mark.parametrize("device", ["frame", "halo"])
def test_a_module_switched_off_on_the_phone_is_not_in_the_menu(
        tmp_path, device):
    g = without(device, tmp_path, "uptime")
    g.open_app("bluetooth")                      # Info > Bluetooth
    g.tap(2)                                     # back: the Info level
    text = g.screen_text()
    assert "Bluetooth" in text and "About" in text
    assert "Uptime" not in text
    g.open_app("uptime")                         # the phone cannot open it
    g.advance(1)
    assert "Uptime" not in g.screen_text()
    g.assert_ok()
    g.stop()


@pytest.mark.parametrize("device", ["frame", "halo"])
def test_a_level_with_every_module_off_is_left_out(tmp_path, device):
    g = without(device, tmp_path, "battery", "tilt", "taptune")
    g.tap(2)
    text = g.screen_text()
    assert "Apps" in text and "Info" in text
    assert "Sensors" not in text
    g.tilt(1)                                    # the next level: Settings
    assert "> Settings" in g.screen_text()
    g.assert_ok()
    g.stop()


@pytest.mark.parametrize("device", ["frame", "halo"])
def test_a_module_that_does_not_load_says_so_in_the_menu(tmp_path, device):
    g = without(device, tmp_path, "uptime",
                files={"uptime.lua": "local _M = {\nreturn _M\n"})
    g.open_app("bluetooth")
    g.tap(2)
    assert "uptime (loa" in g.screen_text()     # cut to Halo's rows there
    g.tilt(1)                                    # onto it
    g.clear_sent()
    g.tap(1)
    assert g.sent(APP_START)
    assert "load failed" in g.screen_text()
    g.tap(2)                                     # back: the menu works on
    assert "Bluetooth" in g.screen_text()
    assert not [l for l in g.errors() if "load failed" not in l]
    g.stop()


@pytest.mark.parametrize("device", ["frame", "halo"])
def test_a_module_that_does_not_load_when_opened_says_why(tmp_path, device):
    # Loaded at start for its label, then short of memory when opened
    # (Scales on Frame, 2026-11-03): its error on screen, as an error of its
    # own shows, and a call from the phone for it -- the answer to what it
    # asked before -- does not take the app down.
    g = without(device, tmp_path)
    (g.sandbox / "stopwatch.lua").write_text("error('not enough memory')")
    g.clear_sent()
    g.open_app("stopwatch")
    assert g.sent(APP_START)
    assert "err:" in g.screen_text()             # Halo wraps it after it
    said = [l for l in g.lines if "Stopwatch err:" in l]
    assert len(said) == 1 and "not enough memory" in said[0]
    g.call("stopwatch", "g0 137")
    g.advance(1)
    assert not [l for l in g.errors() if "Stopwatch err:" not in l]
    g.tap(2)                                     # back: the menu works on
    assert "Stopwatch" in g.screen_text()
    g.stop()


@pytest.mark.parametrize("device", ["frame", "halo"])
def test_a_stale_last_file_goes_at_start(tmp_path, device):
    # last.txt is written on the way into deep sleep, for a wake to read:
    # one left from a boot that was not a wake, or naming a module no
    # longer there, is dropped, and the banner shows as usual
    g = without(device, tmp_path, files={"last.txt": "nosuch"})
    assert not (g.sandbox / "last.txt").exists()
    assert "glaz" in g.screen_text()
    g.assert_ok()
    g.stop()
    g = without(device, tmp_path, files={"last.txt": "stopwatch"})
    assert not (g.sandbox / "last.txt").exists()
    assert "glaz" in g.screen_text() and "Stopwatch" not in g.screen_text()
    g.assert_ok()
    g.stop()


def test_frame_wakes_into_the_menu_when_the_last_module_is_gone(frame):
    frame.open_app("stopwatch")
    frame.tap(3, settle=3.0)
    frame.advance(1)
    assert (frame.sandbox / "last.txt").read_text() == "stopwatch"
    (frame.sandbox / "stopwatch.lua").unlink()   # switched off meanwhile
    frame.tap(1, settle=2.0)
    assert frame.emu.boots == 2
    assert frame.until("Frame app is running", since=2)
    frame.advance(1)
    text = frame.screen_text()
    assert "Apps" in text and "Stopwatch" not in text
    assert not (frame.sandbox / "last.txt").exists()
    frame.assert_ok()


def test_a_long_notification_wraps_at_words_and_ends_with_dots(glasses):
    top_y, _ = LAYOUT[glasses.device]
    glasses.advance(4)
    glasses.notify("Mail", "Ann", "lorem ipsum dolor sit amet consectetur "
                   "adipiscing elit sed do eiusmod tempor incididunt ut "
                   "labore et dolore magna aliqua")
    lines = rows(glasses, top_y)
    assert lines[0] == "Ann"
    if glasses.device == "frame":                # 26 characters a line
        assert lines[1:] == ["lorem ipsum dolor sit amet",
                             "consectetur adipiscing",
                             "elit sed do eiusmod tempor",
                             "incididunt ut labore et.."]
        glasses.screenshot("notification-long")
    else:
        # wrapped to each row's width on the round screen, then shown five
        # rows at a time, the next after Noa's dwell for the page, none cut
        assert lines[1:] == ["lorem ipsum", "dolor sit amet", "consectetur",
                             "adipiscing"]
        glasses.screenshot("notification-long")
        pages = [lines]
        for _ in range(40):                      # 20 s
            glasses.advance(0.5)
            shown = rows(glasses, top_y)
            if shown and shown != pages[-1]:
                pages.append(shown)
        assert pages[1:] == [
            ["elit sed do", "eiusmod", "tempor", "incididunt ut", "labore et"],
            ["dolore", "magna aliqua"]]
        assert not rows(glasses, top_y)          # gone after the last page
    glasses.assert_ok()


def test_a_word_longer_than_a_line_is_cut_into_lines(glasses):
    top_y, _ = LAYOUT[glasses.device]
    glasses.advance(4)
    glasses.notify("Mail", "", "ok Supercalifragilisticexpialidocious!")
    lines = rows(glasses, top_y)
    if glasses.device == "frame":
        assert lines == ["ok", "Supercalifragilisticexpial", "idocious!"]
    else:                                        # each row's width
        assert lines == ["ok", "Supercalifrag", "ilisticexpiali",
                         "docious!"]
    glasses.assert_ok()


def test_a_long_level_scrolls_with_the_cursor(frame):
    top_y, _ = LAYOUT["frame"]
    frame.tap(2)
    frame.tap(1)                                 # Apps: 16 modules
    first = rows(frame, top_y)
    assert len(first) == 5 and first[0].startswith("> ")
    for _ in range(5):
        frame.tilt(1)
    shown = rows(frame, top_y)                   # the sixth: the window moved
    assert len(shown) == 5 and shown[-1].startswith("> ")
    assert shown[0] == "  " + first[1][2:]
    for _ in range(5):
        frame.tilt(-1)
    assert rows(frame, top_y) == first           # back at the top
    frame.tilt(-1)                               # round to the last
    shown = rows(frame, top_y)
    assert shown[-1].startswith("> ") and shown[0] not in first
    frame.tilt(1)                                # and round to the first
    assert rows(frame, top_y) == first
    frame.assert_ok()


def test_after_a_timeout_the_menu_opens_at_the_root(glasses):
    glasses.open_app("about")                    # Info > About
    glasses.advance(6)                           # INFO_TIMEOUT: blank
    assert not glasses.screen_text()
    glasses.clear_sent()
    glasses.tap(2)
    text = glasses.screen_text()
    assert "Apps" in text and "Bluetooth" not in text
    assert bytes([MENU_LEVEL, 1]) in glasses.sent(MENU_LEVEL)
    glasses.assert_ok()


def test_a_tap_on_the_blank_screen_flashes_the_banner_and_keeps_awake(
        glasses):
    glasses.emu.connected = False
    glasses.advance(50)                          # the banner long gone
    assert not glasses.screen_text()
    glasses.tap(1)
    assert "glaz" in glasses.screen_text()
    glasses.advance(4)
    assert not glasses.screen_text()             # gone by itself
    if glasses.device == "frame":
        glasses.advance(20)                      # SLEEP_AFTER from the tap
        assert not glasses.emu.asleep
        glasses.advance(10)
        assert glasses.emu.asleep
    glasses.assert_ok()


def test_frame_stays_awake_for_a_development_host(frame):
    lua(frame, "frame.stay_awake(true)")
    frame.open_app("stopwatch")
    frame.tap(1)                                 # counting
    frame.clear_sent()
    frame.tap(3, settle=3.0)                     # sleep: the eye closes
    frame.advance(1)
    assert frame.emu.boots == 1 and not frame.emu.asleep
    assert frame.sent(APP_STOP)                  # stopped on the way
    assert "Stopwatch" in frame.screen_text()    # and back, from the start
    assert "0:00.0" in frame.screen_text()
    assert not (frame.sandbox / "last.txt").exists()
    frame.assert_ok()


DRAWS = r"""
local _M = { label = 'Stopwatch', mode = 'app' }
local n = 0
function _M.tick() n = n + 1 return 'tick ' .. n end
function _M.draw() error('boom 137') end
return _M
"""

DONE = r"""
local _M = { label = 'Stopwatch', mode = 'app' }
local n = 0
function _M.tick() n = n + 1 return 'tick ' .. n, n >= 6 end
return _M
"""

SLEEPY = r"""
local _M = { label = 'Stopwatch', mode = 'app' }
function _M.tick() return 'tap = sleep' end
function _M.on_tap() return nil, 'sleep' end
return _M
"""


@pytest.mark.parametrize("device", ["frame", "halo"])
def test_a_modules_draw_that_fails_shows_the_error_and_prints_it_once(
        tmp_path, device):
    g = without(device, tmp_path, files={"stopwatch.lua": DRAWS})
    g.open_app("stopwatch")
    g.advance(2)                                 # ticks, each drawn
    lines = g.screen_text().split("\n")
    assert any(l.startswith("err: ") for l in lines)
    if device == "frame":                        # Halo cuts it to its row
        assert "err: stopwatch.lua:5: boom 137" in lines
    assert any(l.startswith("tick") for l in lines)   # its text still shows
    assert len([l for l in g.lines if "boom 137" in l]) == 1
    assert "Stopwatch err:" in [l for l in g.lines if "boom 137" in l][0]
    g.stop()


@pytest.mark.parametrize("device", ["frame", "halo"])
def test_a_module_done_from_its_tick_stops_and_the_menu_comes_back(
        tmp_path, device):
    g = without(device, tmp_path, files={"stopwatch.lua": DONE})
    g.clear_sent()
    g.open_app("stopwatch")
    assert "tick" in g.screen_text()
    assert not g.sent(APP_STOP)
    g.advance(1)                                 # the sixth tick: done
    assert g.sent(APP_STOP)
    text = g.screen_text()
    assert "Apps" in text and "> Stopwatch" in text   # the menu, on it
    assert "tick" not in text
    g.assert_ok()
    g.stop()


@pytest.mark.parametrize("device", ["frame", "halo"])
def test_a_module_may_ask_for_sleep_from_a_tap(tmp_path, device):
    g = without(device, tmp_path, files={"stopwatch.lua": SLEEPY})
    g.open_app("stopwatch")
    g.clear_sent()
    g.tap(1, settle=3.0)
    assert g.sent(APP_STOP)
    assert "Stopwatch" not in g.screen_text()
    if device == "frame":
        assert g.emu.asleep and not g.emu.display.powered
    assert g.running()
    g.assert_ok()
    g.stop()
