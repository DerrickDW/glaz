"""Factchecker (apps/factcheck/factcheck.lua) on Frame, the only frame that
have it: it listens from the start, the sound streamed to the phone; a tap
on the bottom row cuts the conversation there for the phone to check; the
facts the phone keeps shown four at a time, each window asked for as the
view moves, with a mark and a colour by verdict; one opened to read its
check, four lines at a time; notes that go by themselves; the link lost and
back; leaving tells the phone (docs/PROTOCOL.md, "Factchecker").
"""
import struct

import pytest

from glasses import APP_START, APP_STOP, has_module

pytestmark = pytest.mark.module("factcheck")

# Glasses -> phone (apps/factcheck/factcheck.lua)
FACTS, AUDIO, AUDIO_END = 0x01, 0x05, 0x06
REC_DROP, REC_START = 0x10, 0x1F
ROWS = 4

FOUR = [("T", "Water boils at 100 C"), ("F", "Minsk has 137k people"),
        ("M", "Coffee dehydrates"), ("P", "Everest is 8849 m")]
CHECK = ["FALSE", "Minsk has 137 thousand", "people.",
         "About 2 million live in", "Minsk.", "belstat.gov.by"]


def facts(op, a=0, b=0):
    return struct.pack(">BBHH", FACTS, op, a, b)   # Lua's >BBI2I2


def window(session, start, pending=0):
    """The phone's f: for facts [(v, text), ...] from number start, 0 the
    newest, as services/factcheck.dart makes it."""
    tail = max(1, len(session) - ROWS + 1)
    start = tail if start == 0 else min(max(start, 1), tail)
    rows = "".join(f"\n{i}|{v}|{t}" for i, (v, t)
                   in enumerate(session[start - 1:start - 1 + ROWS], start))
    return f"f:{pending}:{len(session)}:{start}{rows}"


def check_window(ident, v, lines, start):
    last = max(1, len(lines) - ROWS + 1)
    start = min(max(start, 1), last)
    body = "".join(f"\n{l}" for l in lines[start - 1:start - 1 + ROWS])
    return f"d:{ident}:{v}:{len(lines)}:{start}{body}"


def asked(g, op):
    """The last FACTS the frame sent with op: (a, b)."""
    for m in reversed(g.sent(FACTS)):
        if m[1] == op:
            return struct.unpack(">HH", m[2:6])
    return None


def answer(g, session, pending=0):
    """The phone answers the frame' last ask for the list."""
    g.call("factcheck", window(session, asked(g, 3)[0], pending))


def opened(g, session=FOUR):
    """Factchecker from the menu, listening, the phone's facts on screen."""
    g.open_app("factcheck")
    if session is not None:
        answer(g, session)
    return g


def numbered(n):
    return [("T", f"Fact {i}") for i in range(1, n + 1)]


def color_of(g, text):
    return next(t.color for t in g.texts() if t.text == text)


def cursor_row(g):
    cursor = next(t for t in g.texts() if t.text == ">")
    return next(t.text for t in g.texts() if t.y == cursor.y and t.x > cursor.x)


# ---------------------------------------------------------------- devices

def test_on_frame_and_halo():
    assert has_module("frame", "factcheck")
    assert has_module("halo", "factcheck")


# ---------------------------------------------------------------- listening

def test_opens_listening_and_asking_for_the_list(frame):
    frame.clear_sent()
    frame.open_app("factcheck")
    sent = frame.sent()
    assert frame.sent(APP_START)
    assert bytes([REC_START, 16, 8, 4]) in sent and facts(3) in sent
    assert frame.emu._mic_on
    assert frame.emu._mic_fmt == (8000, 16)
    text = frame.screen_text()
    assert "Tap when you hear" in text and "a claim to check" in text
    assert "0:00  tap = check" in text
    frame.screenshot("factcheck-empty")
    frame.assert_ok()


def test_the_sound_streams_to_the_phone(frame):
    opened(frame)
    sound = bytes(range(256)) * 13 + b"\x01\x37"
    frame.emu.mic_data.extend(sound)
    frame.advance(1)
    audio = frame.sent(AUDIO)
    assert audio
    assert all(len(m) <= 245 and (len(m) - 1) % 2 == 0 for m in audio)
    assert b"".join(m[1:] for m in audio) == sound
    assert not frame.sent(AUDIO_END)


def test_the_clock_counts_minutes_and_seconds(frame):
    opened(frame)
    frame.advance(137)
    text = frame.screen_text()
    assert "2:17  tap = check" in text or "2:18  tap = check" in text


def test_eight_bit_sound_when_set(frame):
    frame.settings({"factcheck.bits": "8"})
    opened(frame)
    assert frame.sent(REC_START)[-1] == bytes([REC_START, 8, 8, 4])


def test_listening_keeps_it_open_past_the_minute(frame):
    opened(frame)
    frame.clear_sent()
    frame.advance(137)                         # past APP_TIMEOUT, 60 s
    assert not frame.sent(APP_STOP)
    assert frame.emu._mic_on
    frame.assert_ok()


def test_pauses_by_itself_after_half_an_hour(frame):
    opened(frame)
    for _ in range(30):                          # a minute at a time: each
        frame.advance(60)                      # advance() waits 30 s at most
    frame.advance(1)                           # past MAX_LISTEN
    assert not frame.emu._mic_on
    text = frame.screen_text()
    assert "paused (30 min)" in text
    frame.advance(13.7)                        # it stays: not a note
    assert "paused (30 min)" in frame.screen_text()
    frame.clear_sent()
    frame.tap(1)                               # listens again
    assert frame.emu._mic_on
    assert frame.sent(REC_START)
    frame.assert_ok()


# ---------------------------------------------------------------- checking

def test_a_tap_on_the_bottom_row_cuts_and_shows_it_at_once(frame):
    opened(frame)
    frame.clear_sent()
    frame.tap(1)
    assert frame.sent(FACTS) == [facts(1)]
    assert frame.emu._mic_on                   # it goes on listening
    assert not frame.sent(AUDIO_END)
    assert "reading..  tap = check" in frame.screen_text()
    frame.call("factcheck", window(FOUR, 0))   # the phone has read it
    assert "reading.." not in frame.screen_text()
    frame.assert_ok()


def test_the_facts_are_marked_and_coloured_by_verdict(frame):
    opened(frame)
    for text, color in (("+ Water boils at 100 C", "GREEN"),
                        ("x Minsk has 137k people", "RED"),
                        ("~ Coffee dehydrates", "YELLOW"),
                        (". Everest is 8849 m", "WHITE")):
        assert color_of(frame, text) == color
    five = FOUR + [("U", "Cats sleep 16 h")]
    frame.call("factcheck", window(five, 0))
    assert color_of(frame, "? Cats sleep 16 h") == "GREY"
    frame.tilt(-1)
    frame.tilt(-1)
    frame.screenshot("factcheck-list")
    frame.assert_ok()


def test_opening_asks_for_the_newest_four_only(frame):
    frame.clear_sent()
    opened(frame, numbered(137))
    assert asked(frame, 3) == (0, 0)           # the newest, followed
    text = frame.screen_text()
    assert "Fact 133" not in text
    for i in (134, 135, 136, 137):
        assert f"+ Fact {i}" in text
    assert cursor_row(frame).endswith("tap = check")
    assert color_of(frame, cursor_row(frame)) == "YELLOW"
    frame.assert_ok()


def test_tilting_up_asks_for_the_facts_above(frame):
    session = numbered(137)
    opened(frame, session)
    for _ in range(4):
        frame.tilt(-1)
    assert cursor_row(frame) == "+ Fact 134"
    frame.clear_sent()
    frame.tilt(-1)                             # off the top of the window
    assert asked(frame, 3) == (133, 0)
    assert cursor_row(frame) == ".."           # not here yet
    answer(frame, session)
    assert cursor_row(frame) == "+ Fact 133"
    assert "Fact 137" not in frame.screen_text()
    frame.assert_ok()


def test_tilting_back_down_follows_the_newest_again(frame):
    session = numbered(137)
    opened(frame, session)
    for _ in range(5):
        frame.tilt(-1)
    answer(frame, session)
    for _ in range(5):
        frame.tilt(1)
    assert asked(frame, 3) == (0, 0)
    answer(frame, session)
    assert cursor_row(frame).endswith("tap = check")
    assert "+ Fact 137" in frame.screen_text()
    frame.tilt(1)                              # no further
    assert cursor_row(frame).endswith("tap = check")
    frame.assert_ok()


def test_a_window_for_a_view_since_left_is_ignored(frame):
    session = numbered(137)
    opened(frame, session)
    for _ in range(5):
        frame.tilt(-1)
    frame.call("factcheck", window(session, 0))   # the tail, too late
    assert cursor_row(frame) == ".."
    answer(frame, session)
    assert cursor_row(frame) == "+ Fact 133"


def test_the_cursor_stays_on_its_fact_as_the_list_grows(frame):
    opened(frame)
    frame.tilt(-1)
    frame.tilt(-1)
    assert cursor_row(frame) == "~ Coffee dehydrates"
    five = FOUR + [("P", "Cats sleep 16 h")]
    frame.call("factcheck", window(five, 1))   # its window, sent again
    assert cursor_row(frame) == "~ Coffee dehydrates"
    frame.assert_ok()


def test_new_facts_follow_with_the_cursor_below(frame):
    opened(frame)
    five = FOUR + [("P", "Cats sleep 16 h")]
    frame.call("factcheck", window(five, 0))
    text = frame.screen_text()
    assert ". Cats sleep 16 h" in text and "Water boils" not in text
    assert cursor_row(frame).endswith("tap = check")


def test_tilts_with_no_facts_do_nothing(frame):
    opened(frame, [])
    frame.tilt(-1)
    assert cursor_row(frame).endswith("tap = check")
    frame.assert_ok()


# ---------------------------------------------------------------- one fact

def test_a_tap_on_a_fact_opens_its_check(frame):
    opened(frame)
    frame.tilt(-1)
    frame.tilt(-1)
    frame.tilt(-1)
    assert cursor_row(frame) == "x Minsk has 137k people"
    frame.clear_sent()
    frame.tap(1)
    assert frame.sent(FACTS) == [facts(2, 2, 1)]
    assert "loading.." in frame.screen_text()
    frame.call("factcheck", check_window(2, "F", CHECK, 1))
    text = frame.screen_text()
    assert "FALSE" in text and "Minsk has 137 thousand" in text
    assert "Minsk." not in text                  # four lines only
    assert color_of(frame, "FALSE") == "RED"
    assert color_of(frame, "people.") == "WHITE"
    assert "tap = more  v" in text
    frame.screenshot("factcheck-fact")
    frame.assert_ok()


def test_a_check_asks_for_the_next_lines_as_it_scrolls(frame):
    opened(frame)
    for _ in range(3):
        frame.tilt(-1)
    frame.tap(1)
    frame.call("factcheck", check_window(2, "F", CHECK, 1))
    frame.clear_sent()
    frame.tilt(1)
    assert frame.sent(FACTS) == [facts(2, 2, 3)]   # a screen on, 3 rows
    assert "loading.." in frame.screen_text()
    frame.call("factcheck", check_window(2, "F", CHECK, 3))
    text = frame.screen_text()
    assert "FALSE" not in text and "belstat.gov.by" in text
    assert "tap = back  ^" in text
    frame.tilt(-1)
    assert frame.sent(FACTS)[-1] == facts(2, 2, 1)
    frame.call("factcheck", check_window(2, "F", CHECK, 1))
    assert color_of(frame, "FALSE") == "RED"
    frame.assert_ok()


def test_a_tap_reads_a_check_on_and_at_its_end_goes_back(frame):
    # tilting is not needed to read it all: a tap is a screen on
    opened(frame)
    for _ in range(3):
        frame.tilt(-1)
    frame.tap(1)
    frame.call("factcheck", check_window(2, "F", CHECK, 1))
    frame.clear_sent()
    frame.tap(1)
    assert frame.sent(FACTS) == [facts(2, 2, 3)]   # a screen on, 3 rows
    frame.call("factcheck", check_window(2, "F", CHECK, 3))
    text = frame.screen_text()
    assert "belstat.gov.by" in text and "tap = back  ^" in text
    frame.tap(1)                                 # the end: back
    assert asked(frame, 3) == (1, 0)
    answer(frame, FOUR)
    assert cursor_row(frame) == "x Minsk has 137k people"
    frame.assert_ok()


def test_a_check_for_another_fact_is_ignored(frame):
    opened(frame)
    for _ in range(3):
        frame.tilt(-1)
    frame.tap(1)
    frame.call("factcheck", check_window(3, "M", ["PARTLY TRUE"], 1))
    assert "PARTLY TRUE" not in frame.screen_text()
    assert "loading.." in frame.screen_text()


def test_tap_or_double_tap_goes_back_to_the_list(frame):
    opened(frame)
    frame.tilt(-1)
    frame.tap(1)
    frame.call("factcheck",
                 check_window(4, "P", ["CHECKING..", "Everest is 8849 m"], 1))
    frame.clear_sent()
    frame.tap(1)
    assert asked(frame, 3) == (1, 0)           # its window again
    answer(frame, FOUR)
    assert cursor_row(frame) == ". Everest is 8849 m"
    frame.tap(1)
    frame.clear_sent()
    frame.tap(2)
    assert not frame.sent(APP_STOP)            # back, not out
    assert cursor_row(frame) == ". Everest is 8849 m"
    assert frame.emu._mic_on
    frame.assert_ok()


def kb(frame):
    """The Lua heap in use, after a full collection, in KB."""
    frame.send(0x30, b"\x07" + b"collectgarbage('collect') "
                 b"print(collectgarbage('count'))")
    frame.advance(0.2)
    return float(frame.joined(0x09)[-1][1].lstrip(b"+").split()[0])


def test_a_long_session_takes_no_more_memory(frame):
    """The frame hold four facts whatever the phone has: memory after
    paging through 137 is what it was after the first four."""
    def kb():
        return globals()["kb"](frame)

    session = numbered(137)
    opened(frame, session[:4])
    frame.tilt(-1)
    before = kb()
    frame.tilt(1)
    opened_at = kb()
    for _ in range(140):
        frame.tilt(-1)
        if asked(frame, 3)[0] != 0:
            answer(frame, session)
    assert cursor_row(frame) == "+ Fact 1"
    after = kb()
    assert after - min(before, opened_at) < 4    # KB
    frame.assert_ok()


# ---------------------------------------------------------------- notes

def test_a_note_is_grey_and_goes_by_itself(frame):
    opened(frame)
    frame.call("factcheck", "n:No facts in that")
    assert color_of(frame, "No facts in that") == "GREY"
    frame.advance(6)                           # past NOTE_TIME
    assert "No facts in that" not in frame.screen_text()
    assert "tap = check" in frame.screen_text()


def test_an_error_is_red(frame):
    opened(frame)
    frame.call("factcheck", "e:Set up the agent")
    assert color_of(frame, "Set up the agent") == "RED"
    frame.screenshot("factcheck-error")
    frame.assert_ok()


def test_a_late_answer_does_not_start_it_listening(frame):
    frame.clear_sent()
    frame.call("factcheck", window(FOUR, 0))   # not running
    assert not frame.emu._mic_on
    assert not frame.sent(REC_START)
    assert not frame.sent(FACTS)
    frame.assert_ok()


# ---------------------------------------------------------------- the link

def test_the_link_lost_stops_listening_and_back_listens_again(frame):
    opened(frame)
    frame.emu.connected = False
    frame.advance(1)
    assert not frame.emu._mic_on
    assert color_of(frame, "no phone") == "RED"
    frame.advance(13.7)                        # it stays: not a note
    assert "no phone" in frame.screen_text()
    frame.clear_sent()
    frame.emu.connected = True
    frame.advance(1)
    assert frame.emu._mic_on
    sent = frame.sent()
    assert bytes([REC_START, 16, 8, 4]) in sent and facts(3) in sent
    assert "no phone" not in frame.screen_text()
    frame.assert_ok()


def test_asks_for_the_list_again_until_it_comes(frame):
    frame.open_app("factcheck")
    frame.clear_sent()
    frame.advance(3)
    assert not frame.sent(FACTS)
    frame.advance(3)                           # past RETRY, 5 s
    assert frame.sent(FACTS) == [facts(3)]
    frame.call("factcheck", window([], 0))
    frame.clear_sent()
    frame.advance(13.7)
    assert not frame.sent(FACTS)


# ---------------------------------------------------------------- leaving

def test_a_double_tap_from_the_list_leaves_and_tells_the_phone(frame):
    opened(frame)
    frame.clear_sent()
    frame.tap(2)
    assert frame.sent(APP_STOP)
    assert facts(0) in frame.sent()
    assert not frame.sent(REC_DROP)            # that is the Assistant's
    assert not frame.emu._mic_on
    assert "Menu > Apps" in frame.screen_text()
    frame.assert_ok()


def test_opened_again_it_starts_over(frame):
    opened(frame)
    frame.tap(2)
    frame.clear_sent()
    frame.open_app("factcheck")
    assert "Water boils" not in frame.screen_text()
    assert "0:00  tap = check" in frame.screen_text()
    assert frame.sent(FACTS) == [facts(3)]
    frame.assert_ok()


def test_opened_without_a_phone_it_waits_for_one(frame):
    frame.emu.connected = False
    frame.tap(2)                                 # from the menu: the phone
    frame.tap(1)                                 # cannot open it
    frame.tilt(1)
    frame.tap(1)
    assert "Factcheck" in frame.screen_text() or \
        "Fact" in frame.screen_text()
    assert color_of(frame, "no phone") == "RED"
    assert not frame.emu._mic_on
    assert not frame.sent(REC_START)
    frame.emu.connected = True                   # here: it listens
    frame.advance(1)
    assert frame.emu._mic_on
    assert bytes([REC_START, 16, 8, 4]) in frame.sent()
    assert "no phone" not in frame.screen_text()
    frame.assert_ok()


def test_a_microphone_that_does_not_start_says_so(frame):
    frame.send(0x30, b"\x07real_start = frame.microphone.start\n"
               b"frame.microphone.start = function() error('no mic') end")
    frame.advance(0.3)
    frame.clear_sent()
    opened(frame)
    assert color_of(frame, "no microphone") == "RED"
    assert not frame.emu._mic_on
    assert not frame.sent(REC_START)
    frame.advance(13.7)
    assert "no microphone" in frame.screen_text()   # it stays: not a note
    frame.send(0x30, b"\x07frame.microphone.start = real_start")
    frame.advance(0.3)
    frame.tap(1)                                 # a tap tries again
    assert frame.emu._mic_on
    assert bytes([REC_START, 16, 8, 4]) in frame.sent()
    assert "no microphone" not in frame.screen_text()
    frame.assert_ok()

def test_halo_opens_listening(halo):
    halo.clear_sent()
    halo.open_app("factcheck")
    assert halo.sent(APP_START)
    assert halo.sent(REC_START)
    text = halo.module_lines()
    # wrapped to the round screen's rows, nothing cut
    assert text[:3] == ["Tap when", "you hear a", "claim to check"]
    assert not any(l.endswith("..") for l in text)
    halo.assert_ok()


def test_halo_shows_the_facts_from_a_four_fact_window(halo):
    # Halo's screen holds three facts; the phone's window has four
    opened(halo, numbered(6))                    # 3..6, the newest four
    text = halo.module_lines()
    assert any("Fact 6" in l for l in text) and any("Fact 4" in l for l in text)
    assert not any("Fact 3" in l for l in text)
    halo.clear_sent()
    halo.advance(6)
    assert not halo.sent(FACTS)                  # nothing asked again
    halo.assert_ok()


def test_halo_reads_a_check_with_taps(halo):
    opened(halo)
    for _ in range(3):
        halo.tilt(-1)
    halo.tap(1)
    halo.call("factcheck", check_window(2, "F", CHECK, 1))
    text = halo.module_lines()
    assert "FALSE" in text and "tap = more" in " ".join(text)
    halo.clear_sent()
    halo.tap(1)
    assert halo.sent(FACTS) == [facts(2, 2, 3)]  # two rows on, three shown
    halo.call("factcheck", check_window(2, "F", CHECK, 3))  # 3..5 shown
    halo.tap(1)
    assert halo.sent(FACTS)[-1] == facts(2, 2, 4)   # the last three
    halo.call("factcheck", check_window(2, "F", CHECK, 4))
    assert "tap = back" in " ".join(halo.module_lines())
    halo.clear_sent()
    halo.tap(1)
    assert asked(halo, 3) == (2, 0)              # the end: back to the list
    halo.assert_ok()


def test_halo_shows_its_last_three_of_the_phones_four(halo):
    # the phone's windows are four rows from its own tail; Halo shows three:
    # before 0.56.2 it waited for a window from its own tail, which never
    # came, and no list of four facts or more showed
    opened(halo, numbered(5))
    text = halo.screen_text()
    assert "Fact 3" in text and "Fact 4" in text and "Fact 5" in text
    assert "Fact 2" not in text
    halo.assert_ok()


def test_halo_reads_a_check_to_its_end(halo):
    # its last screen starts a line after the phone's last window
    opened(halo, FOUR)
    for _ in range(3):
        halo.tilt(-1)
    halo.tap(1)
    assert asked(halo, 2) == (2, 1)
    halo.call("factcheck", check_window(2, "F", CHECK, 1))
    assert "FALSE" in halo.screen_text()
    for start in (3, 4):
        halo.tilt(1)
        assert asked(halo, 2) == (2, start)
        halo.call("factcheck", check_window(2, "F", CHECK, start))
    text = halo.screen_text()
    assert "belstat.gov" in text and "Minsk." in text
    halo.assert_ok()
