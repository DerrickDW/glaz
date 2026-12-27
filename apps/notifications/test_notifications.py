"""Notifications (apps/notifications/notifications.lua), Apps > Notifications: the
phone's notifications, newest first. The glasses ask for a window of the
list with NOTICES_GET (0x0E, '>BBI4': op 1 the list from a number, op 2 one
by id) and the phone answers through MODULE_CALL ('l:<from>:<total>' and a
'<id>|<line>' each, or 'f:<id>' and its lines; docs/PROTOCOL.md,
"Notifications"). Tilts move the cursor or page an open one, a tap opens
and closes one, a double tap goes back. Frame and Halo (docs/DEVICES.md); exact layout tests use Frame.
"""
import struct

import pytest

from glasses import APP_BACKGROUND, APP_STOP, has_module

pytestmark = pytest.mark.module("notifications")

NOTICES_GET = 0x0E
LIST, ONE = 1, 2


def asked(g):
    """What the glasses asked the phone for: (op, n) each."""
    return [struct.unpack(">BI", m[1:]) for m in g.sent(NOTICES_GET)]


def listing(start, total, ids):
    """The phone's answer to op 1: the notifications from number start."""
    return f"l:{start}:{total}" + "".join(
        f"\n{i}|App: title {i}" for i in ids)


def opened(g, total=3):
    """Notifications on screen with the phone's list of total, newest
    (the highest id) first, ten of them sent."""
    g.clear_sent()
    g.open_app("notifications")
    assert asked(g) == [(LIST, 0)]
    ids = [137 - n for n in range(min(10, total))]
    g.call("notifications", listing(0, total, ids))
    return ids


def ok(g):
    """No error: the harness's, and a module's own, which the app prints
    as '<label> err: <message>' (tests/frame.py errors() looks only for
    'error')."""
    g.assert_ok()
    assert not [l for l in g.lines if " err: " in l], g.lines[-10:]


def rows(g):
    """The module's rows: the screen under the top bar (its crumbs, the
    clock and the battery)."""
    return g.module_lines()


# ---------------------------------------------------------------- the list

def test_opens_loading_and_asks_for_the_newest(frame):
    frame.clear_sent()
    frame.open_app("notifications")
    assert "Notifications" in frame.screen_text()
    assert rows(frame) == ["loading.."]
    # [0x0E, op 1, from 0]: the list from the newest
    assert frame.sent(NOTICES_GET) == [b"\x0e\x01\x00\x00\x00\x00"]
    frame.screenshot("notifications-loading")
    ok(frame)


def test_shows_the_list_with_the_cursor_on_the_newest(frame):
    opened(frame)
    assert rows(frame) == ["> App: title 137", "  App: title 136",
                             "  App: title 135"]
    frame.screenshot("notifications")
    ok(frame)


def test_an_empty_list_says_so(frame):
    frame.open_app("notifications")
    frame.call("notifications", "l:0:0")
    assert rows(frame) == ["no notifications"]
    frame.clear_sent()
    frame.tilt(1)
    frame.tap(1)
    assert rows(frame) == ["no notifications"]
    assert not frame.sent(NOTICES_GET)
    ok(frame)


def test_tilts_move_the_cursor_and_stop_at_the_ends(frame):
    opened(frame)
    frame.tilt(-1)                             # above the newest: stays
    assert rows(frame)[0] == "> App: title 137"
    frame.tilt(1)
    assert rows(frame)[1] == "> App: title 136"
    for _ in range(3):
        frame.tilt(1)
    assert rows(frame) == ["  App: title 137", "  App: title 136",
                             "> App: title 135"]
    frame.tilt(-1)
    assert rows(frame)[1] == "> App: title 136"
    ok(frame)


def test_the_phones_remote_moves_the_cursor(frame):
    opened(frame)
    frame.remote(2, 1)                         # a tilt: next
    assert rows(frame)[1] == "> App: title 136"
    frame.remote(2, 255)                       # previous
    assert rows(frame)[0] == "> App: title 137"
    ok(frame)


def test_five_rows_scroll_with_the_cursor(frame):
    ids = opened(frame, total=137)
    assert len(rows(frame)) == 5
    for _ in range(5):
        frame.tilt(1)
    # the cursor on the sixth, the first gone up
    assert rows(frame) == [f"  App: title {i}" for i in ids[1:5]] + \
        [f"> App: title {ids[5]}"]
    frame.tilt(-1)
    frame.tilt(-1)
    frame.tilt(-1)
    frame.tilt(-1)
    frame.tilt(-1)
    assert rows(frame)[0] == f"> App: title {ids[0]}"
    ok(frame)


def test_past_the_window_it_asks_for_more(frame):
    opened(frame, total=137)                   # numbers 0..9 held
    frame.clear_sent()
    for _ in range(9):
        frame.tilt(1)
    assert not asked(frame)                    # 9 is still held
    frame.tilt(1)                              # 10: rows 6..10
    # from two above the first row, so a tilt back needs no asking
    assert asked(frame) == [(LIST, 4)]
    assert rows(frame)[-1] == "> .."           # not here yet
    frame.call("notifications",
                 listing(4, 137, [137 - n for n in range(4, 14)]))
    assert rows(frame) == [f"  App: title {137 - n}" for n in range(6, 10)] \
        + ["> App: title 127"]
    frame.screenshot("notifications-scrolled")
    ok(frame)


def test_a_tap_on_a_row_not_here_yet_does_nothing(frame):
    opened(frame, total=137)
    for _ in range(10):
        frame.tilt(1)
    frame.clear_sent()
    frame.tap(1)
    assert rows(frame)[-1] == "> .."
    assert not [a for a in asked(frame) if a[0] == ONE]
    ok(frame)


def test_asks_again_after_five_seconds_without_an_answer(frame):
    frame.clear_sent()
    frame.open_app("notifications")
    assert asked(frame) == [(LIST, 0)]
    frame.advance(4)
    assert asked(frame) == [(LIST, 0)]         # not yet
    frame.advance(2)
    assert asked(frame) == [(LIST, 0), (LIST, 0)]
    assert rows(frame) == ["loading.."]
    ok(frame)


def test_an_answer_to_another_request_is_ignored(frame):
    frame.open_app("notifications")
    frame.call("notifications", listing(5, 137, [132]))   # asked from 0
    assert rows(frame) == ["loading.."]
    frame.call("notifications", "f:137\nnot asked for")
    assert rows(frame) == ["loading.."]
    frame.call("notifications", listing(0, 1, [137]))
    assert rows(frame) == ["> App: title 137"]
    ok(frame)


@pytest.mark.parametrize("payload", [
    "", "garbage", "l:", "l:x:3", "x:0:3\n137|App", "l:0\n137|App",
    "l:0:\n137|App", "f:\nno id", "l:-1:3\n137|App",
])
def test_a_malformed_answer_changes_nothing(frame, payload):
    frame.open_app("notifications")
    frame.call("notifications", payload)
    frame.advance(1)
    assert rows(frame) == ["loading.."]
    ok(frame)


def test_a_shorter_list_keeps_the_cursor_on_it(frame):
    opened(frame, total=137)
    for _ in range(10):
        frame.tilt(1)
    # meanwhile the phone dropped all but six
    frame.call("notifications",
                 listing(4, 6, [133, 132]))
    assert rows(frame) == ["> App: title 132"]   # the last one, number 5
    frame.tilt(-1)
    assert rows(frame) == ["> App: title 133", "  App: title 132"]
    ok(frame)


def test_a_malformed_answer_is_not_taken_for_the_list(frame):
    frame.open_app("notifications")
    frame.call("notifications", "l:0\n137|App: no total")
    frame.call("notifications", listing(0, 2, [137, 136]))
    assert rows(frame) == ["> App: title 137", "  App: title 136"]
    ok(frame)


def test_the_empty_list_screen(frame):
    frame.open_app("notifications")
    frame.call("notifications", "l:0:0")
    frame.screenshot("notifications-empty")
    frame.clear_sent()
    frame.advance(10)
    assert not frame.sent(NOTICES_GET)         # an answer: nothing more
    ok(frame)


def test_the_list_is_not_asked_again_while_held(frame):
    opened(frame, total=137)
    frame.clear_sent()
    frame.advance(20)
    for _ in range(4):
        frame.tilt(1)
    assert not frame.sent(NOTICES_GET)
    ok(frame)


def test_a_scroll_request_is_asked_again_after_five_seconds(frame):
    opened(frame, total=137)
    for _ in range(10):
        frame.tilt(1)
    frame.clear_sent()
    frame.advance(5.5)
    assert asked(frame) == [(LIST, 4)]
    assert rows(frame)[-1] == "> .."
    ok(frame)


def scroll(g, n, total=137):
    """n tilts down, the phone answering every ask for more as it comes,
    ten from where asked (the highest id the newest, 137 down)."""
    for _ in range(n):
        g.clear_sent()
        g.tilt(1)
        for op, start in asked(g):
            ids = [137 - k for k in range(start, min(start + 10, total))]
            g.call("notifications", listing(start, total, ids))


def test_back_above_the_window_it_asks_from_two_above(frame):
    opened(frame, total=137)
    scroll(frame, 20)                          # number 20, rows 16..20
    assert rows(frame)[-1] == "> App: title 117"
    frame.clear_sent()
    while rows(frame)[0] != "> ..":            # up to the first not held
        frame.tilt(-1)
    (op, start), = asked(frame)
    assert op == LIST
    assert rows(frame)[0] == "> .."
    # the one under the cursor is two below where it asked from
    frame.call("notifications",
                 listing(start, 137, [137 - n for n in range(start,
                                                            start + 10)]))
    assert rows(frame)[0] == f"> App: title {137 - start - 2}"
    ok(frame)


def test_the_end_of_a_long_list(frame):
    opened(frame, total=12)                    # 0..9 held of 12
    scroll(frame, 11, total=12)
    frame.tilt(1)                              # the oldest: stays
    assert rows(frame) == [f"  App: title {137 - n}" for n in range(7, 11)] \
        + ["> App: title 126"]
    ok(frame)


def test_a_list_with_more_than_its_total_shows_the_total(frame):
    frame.open_app("notifications")
    frame.call("notifications", listing(0, 2, [137, 136, 135]))
    assert rows(frame) == ["> App: title 137", "  App: title 136"]
    for _ in range(3):
        frame.tilt(1)
    assert rows(frame) == ["  App: title 137", "> App: title 136"]
    ok(frame)


def test_a_notification_coming_in_covers_the_list_for_a_while(frame):
    opened(frame)
    frame.notify("Mail", "From 137", "hello")
    assert "From 137" in frame.screen_text()
    frame.advance(6)
    assert rows(frame)[0] == "> App: title 137"
    ok(frame)


# ---------------------------------------------------------------- one open

def test_a_tap_opens_one_and_shows_it_all(frame):
    opened(frame)
    frame.tilt(1)
    frame.clear_sent()
    frame.tap(1)
    assert rows(frame) == ["loading.."]
    assert asked(frame) == [(ONE, 136)]
    frame.call("notifications",
                 "f:136\n15:30 App\nTitle 136\nfirst line\n\nsecond line")
    # empty lines are left out
    assert rows(frame) == ["15:30 App", "Title 136", "first line",
                             "second line"]
    frame.screenshot("notifications-open")
    ok(frame)


def test_an_open_one_without_lines_says_empty(frame):
    opened(frame)
    frame.tap(1)
    frame.call("notifications", "f:137")
    assert rows(frame) == ["(empty)"]
    ok(frame)


def test_one_the_phone_no_longer_keeps_says_gone(frame):
    opened(frame)
    frame.tap(1)
    frame.call("notifications", "f:137\n(gone)")
    assert rows(frame) == ["(gone)"]
    ok(frame)


def test_an_answer_for_another_one_is_ignored(frame):
    opened(frame)
    frame.tap(1)                               # 137
    frame.call("notifications", "f:136\nnot this one")
    assert rows(frame) == ["loading.."]
    frame.call("notifications", listing(0, 3, [1, 2, 3]))   # not asked
    assert rows(frame) == ["loading.."]
    ok(frame)


def test_opening_asks_again_after_five_seconds(frame):
    opened(frame)
    frame.clear_sent()
    frame.tap(1)                               # asked 0..1 s after it
    assert asked(frame) == [(ONE, 137)]
    frame.advance(3.5)
    assert asked(frame) == [(ONE, 137)]
    frame.advance(2)
    assert asked(frame) == [(ONE, 137), (ONE, 137)]
    ok(frame)


def test_tilts_page_a_long_one_by_four_lines(frame):
    opened(frame)
    frame.tap(1)
    lines = [f"line {n}" for n in range(1, 14)]   # 13 lines
    frame.call("notifications", "f:137\n" + "\n".join(lines))
    assert rows(frame) == lines[0:5]
    frame.tilt(1)
    assert rows(frame) == lines[4:9]           # the last row stays on top
    frame.tilt(1)
    assert rows(frame) == lines[8:13]
    frame.tilt(1)
    assert rows(frame) == lines[8:13]          # the end
    frame.tilt(-1)
    assert rows(frame) == lines[4:9]
    frame.tilt(-1)
    frame.tilt(-1)
    assert rows(frame) == lines[0:5]           # the start
    ok(frame)


def test_taps_read_a_long_one_on_and_at_its_end_close_it(glasses):
    # tilting is not needed to read it all: a tap is a page on
    opened(glasses)
    glasses.tap(1)
    lines = [f"line {n}" for n in range(1, 14)]   # 13 lines
    glasses.call("notifications", "f:137\n" + "\n".join(lines))
    assert rows(glasses) == lines[0:5]
    glasses.tap(1)
    assert rows(glasses) == lines[4:9]         # the last row stays on top
    glasses.tap(1)
    assert rows(glasses) == lines[8:13]        # the end
    glasses.tap(1)
    assert rows(glasses)[0].startswith(("> App: titl", "App: titl"))  # list
    ok(glasses)


def test_tilts_do_nothing_while_it_loads(frame):
    opened(frame)
    frame.tap(1)
    frame.tilt(1)
    assert rows(frame) == ["loading.."]
    frame.call("notifications", "f:137\nall of it")
    assert rows(frame) == ["all of it"]
    ok(frame)


def test_a_tap_closes_it_with_the_cursor_where_it_was(frame):
    opened(frame)
    frame.tilt(1)
    frame.tilt(1)
    frame.tap(1)
    frame.call("notifications", "f:135\nthe third")
    frame.clear_sent()
    frame.tap(1)
    assert rows(frame)[2] == "> App: title 135"
    assert not frame.sent(NOTICES_GET)         # the list is still held
    ok(frame)


def test_a_double_tap_closes_it_too(frame):
    opened(frame)
    frame.tap(1)
    frame.call("notifications", "f:137\nthe newest")
    frame.clear_sent()
    frame.tap(2)
    assert rows(frame)[0] == "> App: title 137"
    assert not frame.sent(APP_STOP)            # still in Notifications
    ok(frame)


def test_closed_while_loading_a_late_answer_is_ignored(frame):
    opened(frame)
    frame.tap(1)
    frame.tap(1)                               # back before the answer
    frame.call("notifications", "f:137\ntoo late")
    assert rows(frame)[0] == "> App: title 137"
    ok(frame)


def test_a_short_one_does_not_page(frame):
    opened(frame)
    frame.tap(1)
    frame.call("notifications", "f:137\none\ntwo\nthree")
    frame.tilt(1)
    assert rows(frame) == ["one", "two", "three"]
    frame.tilt(-1)
    assert rows(frame) == ["one", "two", "three"]
    ok(frame)


def test_reopened_it_starts_from_the_top(frame):
    opened(frame)
    frame.tap(1)
    lines = [f"line {n}" for n in range(1, 14)]
    frame.call("notifications", "f:137\n" + "\n".join(lines))
    frame.tilt(1)
    frame.tap(2)                               # back to the list
    frame.clear_sent()
    frame.tap(1)                               # the same one again
    assert rows(frame) == ["loading.."]
    assert asked(frame) == [(ONE, 137)]        # not kept: asked anew
    frame.call("notifications", "f:137\n" + "\n".join(lines))
    assert rows(frame) == lines[0:5]
    ok(frame)


def test_opened_while_the_list_was_asked_for_more(frame):
    opened(frame, total=137)
    for _ in range(10):
        frame.tilt(1)                          # asks from 4
    frame.tilt(-1)                             # 9, held
    frame.clear_sent()
    frame.tap(1)
    assert asked(frame) == [(ONE, 128)]
    # the list's answer, late: no longer asked for
    frame.call("notifications",
                 listing(4, 137, [137 - n for n in range(4, 14)]))
    assert rows(frame) == ["loading.."]
    frame.call("notifications", "f:128\nthe tenth")
    assert rows(frame) == ["the tenth"]
    frame.clear_sent()
    frame.tap(1)                               # back: the rows still asked
    assert asked(frame) == [(LIST, 4)]
    assert rows(frame)[3] == "> App: title 128"
    ok(frame)


# ---------------------------------------------------------------- leaving

def test_a_double_tap_in_the_list_leaves_to_the_menu(frame):
    opened(frame)
    frame.clear_sent()
    frame.tap(2)
    assert frame.sent(APP_STOP)
    assert not frame.sent(APP_BACKGROUND)      # nothing left running
    assert "Apps" in frame.screen_text()
    assert "App: title 137" not in frame.screen_text()
    ok(frame)


def test_an_answer_after_leaving_is_dropped(frame):
    frame.open_app("notifications")
    frame.tap(2)                               # left before the answer
    menu = frame.screen_text()
    frame.clear_sent()
    frame.call("notifications", listing(0, 3, [137, 136, 135]))
    frame.advance(1)
    assert frame.screen_text() == menu
    assert not frame.sent(APP_BACKGROUND)
    ok(frame)


def test_opened_again_it_asks_afresh(frame):
    opened(frame)
    frame.tilt(1)
    frame.tap(2)
    ids = opened(frame)                        # asks from 0 again
    assert rows(frame)[0] == f"> App: title {ids[0]}"
    ok(frame)


def test_left_alone_for_a_minute_it_closes(frame):
    opened(frame)
    frame.clear_sent()
    frame.advance(55)
    assert not frame.sent(APP_STOP)
    frame.advance(10)
    assert frame.sent(APP_STOP)
    assert "App: title 137" not in frame.screen_text()
    ok(frame)


# ---------------------------------------------------------------- no phone

def phone_gone(g):
    """Notifications opened, then the phone gone before it answered: the
    next ask, five seconds on, finds no link. Nothing comes from the phone
    without one, so no APP_OPEN either."""
    g.open_app("notifications")
    g.emu.connected = False
    g.clear_sent()
    g.advance(5.5)


def test_without_the_phone_it_says_no_phone(frame):
    phone_gone(frame)
    assert rows(frame) == ["no phone"]
    assert not frame.sent(NOTICES_GET)
    frame.screenshot("notifications-no-phone")
    ok(frame)


def test_a_tap_on_no_phone_tries_again_and_finds_none(frame):
    phone_gone(frame)
    frame.tap(1)
    frame.tilt(1)
    assert rows(frame) == ["no phone"]
    assert not frame.sent(NOTICES_GET)
    ok(frame)


def test_with_the_phone_back_it_asks(frame):
    phone_gone(frame)
    frame.emu.connected = True
    frame.advance(1.5)
    assert asked(frame) == [(LIST, 0)]
    frame.call("notifications", listing(0, 1, [137]))
    assert rows(frame) == ["> App: title 137"]
    ok(frame)


def test_with_the_phone_back_no_phone_goes_at_once(frame):
    """Once asked again, the screen says it is loading, not that there is
    no phone."""
    phone_gone(frame)
    frame.emu.connected = True
    frame.advance(1.5)
    assert asked(frame) == [(LIST, 0)]
    assert rows(frame) == ["loading.."]
    ok(frame)


def test_one_opened_without_the_phone_comes_when_it_is_back(frame):
    opened(frame)
    frame.emu.connected = False
    frame.clear_sent()
    frame.tap(1)
    frame.advance(6)
    assert rows(frame) == ["loading.."]
    assert not frame.sent(NOTICES_GET)
    frame.emu.connected = True
    frame.advance(1)
    assert asked(frame) == [(ONE, 137)]
    frame.call("notifications", "f:137\nhere at last")
    assert rows(frame) == ["here at last"]
    ok(frame)


def test_with_the_list_held_a_lost_phone_takes_no_tap(frame):
    """The list was there, the phone went while asking for more and came
    back: the first tap on a row opens it."""
    opened(frame, total=137)
    frame.emu.connected = False
    for _ in range(10):
        frame.tilt(1)                            # asks: no phone
    frame.advance(1)
    assert rows(frame)[-1] == "> .."
    for _ in range(5):
        frame.tilt(-1)                           # 5..9, all held
    frame.emu.connected = True
    frame.advance(1)
    frame.clear_sent()
    frame.tap(1)
    assert asked(frame) == [(ONE, 132)]
    assert rows(frame) == ["loading.."]
    ok(frame)


def test_on_frame_and_halo():
    assert has_module("frame", "notifications")
    assert has_module("halo", "notifications")


# ---------------------------------------------------------------- edges

def test_all_gone_while_scrolled_says_none(frame):
    opened(frame, total=137)
    for _ in range(10):
        frame.tilt(1)                          # asks from 4
    frame.call("notifications", "l:4:0")       # the phone cleared them
    assert rows(frame) == ["no notifications"]
    frame.clear_sent()
    frame.tilt(-1)
    frame.tap(1)
    frame.advance(6)
    assert rows(frame) == ["no notifications"]
    assert not frame.sent(NOTICES_GET)
    ok(frame)


def test_the_highest_id_is_asked_for_whole(frame):
    frame.open_app("notifications")
    frame.call("notifications", "l:0:1\n4294967295|App: the last id")
    frame.clear_sent()
    frame.tap(1)
    assert asked(frame) == [(ONE, 4294967295)]
    frame.call("notifications", "f:4294967295\nall of it")
    assert rows(frame) == ["all of it"]
    ok(frame)


def test_ten_of_ten_held_asks_nothing_more(frame):
    opened(frame, total=10)
    frame.clear_sent()
    for _ in range(12):                          # past the last
        frame.tilt(1)
    assert rows(frame)[-1] == "> App: title 128"
    assert not frame.sent(NOTICES_GET)
    ok(frame)


def test_eleven_asks_for_the_last_one(frame):
    opened(frame, total=11)                    # 0..9 held
    frame.clear_sent()
    for _ in range(10):
        frame.tilt(1)
    assert asked(frame) == [(LIST, 4)]
    frame.call("notifications", listing(4, 11, [137 - n for n in
                                                  range(4, 11)]))
    assert rows(frame)[-1] == "> App: title 127"
    ok(frame)


def test_the_same_answer_twice_does_not_page_back(frame):
    opened(frame)
    frame.tap(1)
    lines = [f"line {n}" for n in range(1, 14)]
    frame.call("notifications", "f:137\n" + "\n".join(lines))
    frame.tilt(1)
    assert rows(frame) == lines[4:9]
    frame.call("notifications", "f:137\n" + "\n".join(lines))  # again
    assert rows(frame) == lines[4:9]
    ok(frame)


def test_a_long_one_in_cyrillic_split_over_packets(frame):
    """900 bytes, as the phone sends at most: Bluetooth cuts it every 200
    bytes, inside a letter too; the frame put it together first."""
    opened(frame)
    frame.tap(1)
    lines = [f"Строка текста {n}" for n in range(1, 31)]
    arg = "f:137\n" + "\n".join(lines)
    raw = b"notifications\n" + arg.encode()      # MODULE_CALL's payload
    assert 800 < len(raw) <= 900
    assert any(0x80 <= raw[n] < 0xC0 for n in range(200, len(raw), 200))
    frame.call("notifications", arg)
    assert rows(frame) == lines[0:5]
    for _ in range(9):
        frame.tilt(1)
    assert rows(frame) == lines[25:30]         # the end, whole
    ok(frame)


def test_rapid_taps_open_close_and_open_again(frame):
    opened(frame)
    frame.clear_sent()
    frame.tap(1)                               # open: asks
    frame.tap(1)                               # closed before the answer
    frame.tap(1)                               # open again: asks again
    assert asked(frame) == [(ONE, 137), (ONE, 137)]
    frame.call("notifications", "f:137\nthe newest")
    assert rows(frame) == ["the newest"]
    frame.call("notifications", "f:137\nthe newest")   # the first's, late
    assert rows(frame) == ["the newest"]
    ok(frame)

def test_halo_opens_and_asks(halo):
    """Smoke: Halo gets the module; the phone cuts the titles to its rows
    (exact list layout stays Frame-tested above)."""
    halo.clear_sent()
    halo.open_app("notifications")
    assert asked(halo) == [(LIST, 0)]
    assert "loading" in halo.screen_text()
    halo.call("notifications", listing(0, 1, [137]))
    assert "App" in halo.screen_text()
    ok(halo)
