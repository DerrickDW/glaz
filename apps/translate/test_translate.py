"""Translate (apps/translate/translate.lua), Frame and Halo: the chooser of Voice and
Photo, the mode kept as a pref; Voice streams the microphone with
REC_START's fourth byte 2, a tap pauses and listens again; Photo sends a
photo with PHOTO_FROM 255; the log window the phone sends (w:, n:, s:,
x:), following its end and scrolling back with TRANSLATE requests; the
link lost and back, the 30-minute pause, settings and bad payloads
(docs/PROTOCOL.md, "Translate").
"""
import struct

import pytest

from glasses import (APP_BACKGROUND, APP_START, APP_STOP, LUA_EVAL,
                     LUA_RESULT, Glasses, has_module)

pytestmark = pytest.mark.module("translate")

TRANSLATE, REC_START, AUDIO, AUDIO_END, REC_DROP = 0x0F, 0x1F, 0x05, 0x06, 0x10
PHOTO_FROM, CHUNK, END = 0x1A, 0x07, 0x08
PACKET = 242          # max_length() 243, less the code, made even
TOP_Y, ROW_H = 65, 55
STATUS_Y = TOP_Y + ROW_H * 4
# Translate, the camera library and glaz_photo take some 40 KB here, as
# source with its debug information and 64-bit pointers, and the photo
# finds no room; on Frame they are bytecode, 32-bit, and smaller
# (docs/TESTING.md, "Memory")
PHOTO_HEAP = pytest.mark.heap(16)


def asks(g) -> list[tuple]:
    """The TRANSLATE requests sent: (op, sess, from, count) each."""
    return [struct.unpack(">BBHB", m[1:]) for m in g.sent(TRANSLATE)]


def window(g, sess, start, total, f, lines=()):
    """The phone's w: answer or push, lines as 'K|text'."""
    g.call("translate", f"w:{sess}:{start}:{total}:{f}" +
           "".join("\n" + l for l in lines))
    g.advance(0.3)


def log(start, n, kind="T"):
    """n lines of the log from line number start."""
    return [f"{kind}|line {i}" for i in range(start, start + n)]


def status(g) -> str:
    rows = [t.text for t in g.texts() if t.y == STATUS_Y]
    return rows[-1] if rows else ""


def cursor_row(g) -> int:
    """The chooser's row with the '>' on it, 0 Voice, 1 Photo."""
    ys = [t.y for t in g.texts() if t.text == ">"]
    assert len(ys) == 1, g.texts()
    return (ys[0] - TOP_Y) // ROW_H


def voice(g):
    """Translate on screen, Voice picked."""
    g.open_app("translate")
    g.clear_sent()
    g.tap(1)


def photo_mode(g):
    g.open_app("translate")
    g.tilt(1)
    g.clear_sent()
    g.tap(1)


def lua(g, code: str) -> bytes:
    """Runs code in the app's globals, as the phone's Lua console does."""
    g.send(LUA_EVAL, b"\x89" + code.encode())
    g.advance(0.5)
    answers = [a for i, a in g.joined(LUA_RESULT) if i == 0x89]
    assert answers and answers[-1][:1] == b"+", answers
    return answers[-1]


def audio(g) -> bytes:
    return b"".join(m[1:] for m in g.sent(AUDIO))


def red_dot(g) -> bool:
    """The recording dot, red, in the top bar where the icon goes."""
    img = g.image()
    return any(r > 150 and gr < 100 and b < 100
               for x in range(370, 396) for y in range(0, 24)
               for r, gr, b in [img.getpixel((x, y))])


def photos(g) -> list[bytes]:
    out, jpeg = [], None
    for m in g.sent():
        if m[0] == PHOTO_FROM:
            jpeg = bytearray()
        elif m[0] == CHUNK and jpeg is not None:
            jpeg.extend(m[1:])
        elif m == bytes([END]) and jpeg is not None:
            out.append(bytes(jpeg))
            jpeg = None
    return out


def scrolled_back(g):
    """Voice with a log of 10 lines, scrolled back a screen: lines 3..6
    on screen, 0..7 held."""
    voice(g)
    window(g, 1, 6, 10, 1, log(6, 4))
    g.clear_sent()
    g.tilt(-1)
    assert asks(g) == [(1, 1, 0, 8)]
    window(g, 1, 0, 10, 0, log(0, 8))


# ---------------------------------------------------------------- where

def test_only_frame_has_it():
    assert has_module("frame", "translate")
    assert has_module("halo", "translate")




def test_opens_on_the_chooser_asking_nothing(frame):
    frame.clear_sent()
    frame.open_app("translate")
    assert frame.sent(APP_START)
    text = frame.screen_text()
    for s in ("Voice", "Photo", "en > ru", "tap = pick"):
        assert s in text
    assert cursor_row(frame) == 0
    assert not frame.sent(TRANSLATE)
    assert not frame.sent(REC_START)
    assert not red_dot(frame)
    frame.screenshot("translate")
    frame.assert_ok()


def test_the_chooser_shows_the_phones_languages(frame):
    frame.settings({"translate.from": "de", "translate.to": "uk"})
    frame.open_app("translate")
    assert "de > uk" in frame.screen_text()
    frame.assert_ok()


def test_tilting_moves_the_cursor_round(frame):
    frame.open_app("translate")
    frame.tilt(1)
    assert cursor_row(frame) == 1
    frame.tilt(1)
    assert cursor_row(frame) == 0
    frame.tilt(-1)
    assert cursor_row(frame) == 1
    frame.remote(2, 255)                       # the phone's remote
    assert cursor_row(frame) == 0
    frame.assert_ok()


def test_the_phone_is_not_heard_in_the_chooser(frame):
    frame.open_app("translate")
    before = frame.screen_text()
    window(frame, 1, 0, 1, 1, ["T|137"])
    frame.call("translate", "s:downloading en>ru..")
    frame.advance(0.5)
    assert frame.screen_text() == before
    frame.assert_ok()


def test_a_double_tap_in_the_chooser_leaves(frame):
    frame.open_app("translate")
    frame.clear_sent()
    frame.tap(2)
    assert frame.sent(APP_STOP)
    assert not frame.sent(TRANSLATE)           # nothing was open
    assert "Voice" not in frame.screen_text()
    frame.assert_ok()


def test_not_running_it_ignores_the_phone(frame):
    frame.tap(2)                               # the menu
    menu = frame.screen_text()
    frame.clear_sent()
    frame.call("translate", "w:1:0:1:1\nT|137")
    frame.advance(1)
    assert not frame.sent(APP_BACKGROUND)
    assert not frame.sent(TRANSLATE)
    assert frame.screen_text() == menu
    frame.assert_ok()


# ---------------------------------------------------------------- Voice

def test_voice_asks_for_the_tail_and_listens(frame):
    voice(frame)
    assert asks(frame) == [(2, 0, 0, 4)]
    assert frame.sent(REC_START) == [bytes([REC_START, 16, 8, 2])]
    order = [m[0] for m in frame.sent() if m[0] in (TRANSLATE, REC_START)]
    assert order == [TRANSLATE, REC_START]
    assert "loading.." in frame.screen_text()
    assert status(frame) == "-  listening"
    assert red_dot(frame)
    frame.assert_ok()


def test_an_empty_log_says_it_listens(frame):
    voice(frame)
    window(frame, 1, 0, 0, 1)
    assert "listening.." in frame.screen_text()
    assert status(frame) == "-  listening"
    frame.screenshot("translate-listening")
    frame.assert_ok()


def test_the_log_is_shown_in_its_colours(frame):
    voice(frame)
    window(frame, 1, 0, 5, 1, ["I|en > ru 13:37", "S|good morning",
                                 "T|dobroe utro", "E|not translated: 137",
                                 "P|how are"])
    shown = {t.text: t.color for t in frame.texts()}
    # the tail: the last four of the five
    assert "en > ru 13:37" not in shown
    assert shown["good morning"] == "GREY"
    assert shown["dobroe utro"] == "WHITE"
    assert shown["not translated: 137"] == "RED"
    assert shown["how are"] == "GREY"
    assert status(frame) == "5:5  listening"
    frame.screenshot("translate-log")
    frame.assert_ok()


def test_an_info_line_is_sky_blue_and_text_splits_on_the_first_bar(frame):
    voice(frame)
    window(frame, 1, 0, 2, 1, ["I|en > ru 13:37", "T|a|b"])
    shown = {t.text: t.color for t in frame.texts()}
    assert shown["en > ru 13:37"] == "SKYBLUE"
    assert "a|b" in shown
    frame.assert_ok()


def test_empty_lines_are_not_drawn(frame):
    voice(frame)
    window(frame, 1, 0, 2, 1, ["T|", "T|137"])
    rows = [t for t in frame.texts() if TOP_Y <= t.y < STATUS_Y]
    assert [t.text for t in rows] == ["137"]
    frame.assert_ok()


def test_the_status_row_is_all_in_the_font(frame):
    from frame_emulator.display import Fonts
    glyphs = Fonts.get().glyphs
    voice(frame)
    window(frame, 1, 133, 137, 1, log(133, 4))
    assert status(frame) == "137:137  listening"
    assert all(ord(c) in glyphs for c in status(frame))
    frame.assert_ok()


def test_the_tail_answer_is_not_asked_again(frame):
    voice(frame)
    window(frame, 1, 133, 137, 1, log(133, 4))
    assert status(frame) == "137:137  listening"
    frame.clear_sent()
    frame.advance(13.7)
    assert not frame.sent(TRANSLATE)
    frame.assert_ok()


def test_pushes_scroll_new_lines_in(frame):
    voice(frame)
    window(frame, 1, 0, 2, 1, log(0, 2))
    window(frame, 1, 133, 137, 1, log(133, 4))
    text = frame.screen_text()
    assert "line 136" in text and "line 1\n" not in text + "\n"
    assert status(frame) == "137:137  listening"
    frame.assert_ok()


def test_no_answer_asks_again_after_five_seconds(frame):
    voice(frame)
    frame.clear_sent()
    frame.advance(4)
    assert not frame.sent(TRANSLATE)
    frame.advance(1.5)
    assert asks(frame) == [(2, 0, 0, 4)]
    frame.assert_ok()


def test_the_microphones_bytes_go_to_the_phone(frame):
    voice(frame)
    sound = bytes(i % 251 for i in range(137 * 10))
    frame.emu.mic_data.extend(sound)
    frame.advance(1)
    assert audio(frame) == sound
    assert all(len(p) - 1 <= PACKET and (len(p) - 1) % 2 == 0
               for p in frame.sent(AUDIO))
    assert frame.emu._mic_fmt == (8000, 16)
    frame.assert_ok()


def test_a_tap_pauses_and_another_listens_again(frame):
    voice(frame)
    window(frame, 1, 0, 0, 1)
    frame.emu.mic_data.extend(b"\x89" * 1370)
    frame.clear_sent()
    frame.tap(1)
    assert audio(frame) == b"\x89" * 1370      # what was left goes first
    assert frame.sent()[-1] == bytes([AUDIO_END])
    assert not frame.sent(REC_DROP)
    assert not frame.emu._mic_on
    assert "paused, tap to listen" in frame.screen_text()
    assert status(frame) == "-  paused"
    assert not red_dot(frame)
    frame.screenshot("translate-paused")
    frame.clear_sent()
    frame.tap(1)
    assert frame.sent(REC_START) == [bytes([REC_START, 16, 8, 2])]
    assert status(frame) == "-  listening"
    assert red_dot(frame)
    frame.assert_ok()


@pytest.mark.parametrize("bits,sent", [("8", 8), ("16", 16), ("137", 16),
                                       ("nonsense", 16)])
def test_quality_is_8_or_16_bit(frame, bits, sent):
    frame.settings({"translate.bits": bits})
    voice(frame)
    assert frame.sent(REC_START) == [bytes([REC_START, sent, 8, 2])]
    assert frame.emu._mic_fmt == (8000, sent)
    frame.assert_ok()


def test_listening_keeps_it_open_and_pausing_lets_it_close(frame):
    voice(frame)
    window(frame, 1, 0, 0, 1)
    frame.advance(65)                          # past APP_TIMEOUT
    assert "listening.." in frame.screen_text()
    frame.tap(1)
    frame.clear_sent()
    frame.advance(65)
    assert frame.sent(APP_STOP)
    assert asks(frame) == [(0, 1, 0, 0)]       # the phone is told
    assert not frame.sent(APP_BACKGROUND)
    frame.assert_ok()


def test_it_pauses_itself_after_30_minutes(frame):
    voice(frame)
    window(frame, 1, 0, 0, 1)
    frame.clear_sent()
    frame.advance(1795)
    assert not frame.sent(AUDIO_END)
    frame.advance(10)
    assert frame.sent(AUDIO_END)
    assert status(frame) == "-  paused (30 min)"
    assert not red_dot(frame)
    frame.tap(1)                                 # on again: the note goes
    assert status(frame) == "-  listening"
    frame.assert_ok()


def test_a_double_tap_ends_the_sound_and_closes_the_session(frame):
    voice(frame)
    window(frame, 137, 0, 0, 1)
    frame.clear_sent()
    frame.tap(2)
    codes = [m[0] for m in frame.sent()]
    assert codes == [AUDIO_END, TRANSLATE]
    assert asks(frame) == [(0, 137, 0, 0)]
    assert not frame.emu._mic_on
    assert not red_dot(frame)
    assert cursor_row(frame) == 0              # back on the chooser
    assert "tap = pick" in frame.screen_text()
    frame.clear_sent()
    frame.tap(2)
    assert frame.sent(APP_STOP)
    assert not frame.sent(TRANSLATE)           # closed once only
    frame.assert_ok()


def test_back_on_the_chooser_the_phone_is_not_heard(frame):
    voice(frame)
    window(frame, 1, 0, 0, 1)
    frame.tap(2)
    before = frame.screen_text()
    frame.call("translate", "x:Translate is off on phone")
    window(frame, 1, 0, 1, 1, ["T|137"])
    assert frame.screen_text() == before
    frame.assert_ok()


# ---------------------------------------------------------------- the phone

def test_the_status_row_shows_the_phones_text_and_clears(frame):
    voice(frame)
    window(frame, 1, 0, 0, 1)
    frame.call("translate", "s:downloading en>ru..")
    assert status(frame) == "-  downloading en>ru.."
    assert frame.emu._mic_on                   # still listening
    frame.call("translate", "s:")
    assert status(frame) == "-  listening"
    frame.assert_ok()


def test_x_stops_the_microphone(frame):
    voice(frame)
    window(frame, 1, 0, 0, 1)
    frame.clear_sent()
    frame.call("translate", "x:Translate is off on phone")
    assert frame.sent(AUDIO_END)
    assert not frame.emu._mic_on
    assert not red_dot(frame)
    assert status(frame) == "-  Translate is off on phone"
    assert "paused, tap to listen" in frame.screen_text()
    frame.screenshot("translate-off-on-phone")
    frame.assert_ok()


def test_n_while_following_asks_for_the_tail_again(frame):
    voice(frame)
    window(frame, 1, 0, 2, 1, log(0, 2))
    frame.clear_sent()
    frame.call("translate", "n:1:3")
    frame.advance(0.5)
    assert asks(frame) == [(2, 1, 0, 4)]
    frame.assert_ok()


def test_a_new_session_drops_the_lines_and_follows_its_end(frame):
    voice(frame)
    window(frame, 1, 0, 2, 1, log(0, 2))
    frame.clear_sent()
    frame.call("translate", "n:137:4000")
    frame.advance(0.5)
    assert "line 0" not in frame.screen_text()
    assert "loading.." in frame.screen_text()
    assert asks(frame) == [(2, 137, 0, 4)]
    frame.assert_ok()


def test_a_window_of_a_new_session_replaces_the_old(frame):
    voice(frame)
    window(frame, 1, 0, 2, 1, log(0, 2))
    window(frame, 2, 0, 1, 1, ["T|137"])
    text = frame.screen_text()
    assert "137" in text and "line 0" not in text
    assert status(frame) == "1:1  listening"
    frame.clear_sent()
    frame.advance(1)
    assert not frame.sent(TRANSLATE)
    frame.assert_ok()


@pytest.mark.parametrize("arg", ["", "137", "w:", "w:1:0:2", "w:a:0:1:1",
                                 "n:1", "n:x:137", "q:137", "W:1:0:1:1"])
def test_payloads_it_does_not_know_change_nothing(frame, arg):
    voice(frame)
    window(frame, 1, 0, 1, 1, ["T|137"])
    before = frame.screen_text()
    frame.call("translate", arg)
    frame.advance(0.5)
    assert frame.screen_text() == before
    frame.assert_ok()


def test_lines_without_a_kind_are_skipped(frame):
    voice(frame)
    window(frame, 1, 0, 1, 1, ["no bar here", "T|137"])
    text = frame.screen_text()
    assert "137" in text and "no bar here" not in text
    frame.assert_ok()


# ---------------------------------------------------------------- scrolling

def test_a_tilt_left_scrolls_back_a_screen(frame):
    voice(frame)
    window(frame, 1, 6, 10, 1, log(6, 4))
    frame.clear_sent()
    frame.tilt(-1)
    assert asks(frame) == [(1, 1, 0, 8)]       # four above, eight
    assert "loading.." in frame.screen_text()
    window(frame, 1, 0, 10, 0, log(0, 8))
    text = frame.screen_text()
    for i in range(3, 7):
        assert f"line {i}" in text
    assert "line 7" not in text and "line 2" not in text
    assert status(frame) == "7:10  listening  ^"
    frame.screenshot("translate-scrolled-back")
    frame.assert_ok()


def test_a_tilt_right_on_the_end_does_nothing(frame):
    voice(frame)
    window(frame, 1, 6, 10, 1, log(6, 4))
    frame.clear_sent()
    frame.tilt(1)
    assert not frame.sent(TRANSLATE)
    assert status(frame) == "10:10  listening"
    frame.assert_ok()


def test_a_tilt_left_at_the_start_does_nothing(frame):
    voice(frame)
    window(frame, 1, 0, 3, 1, log(0, 3))
    frame.clear_sent()
    frame.tilt(-1)
    assert not frame.sent(TRANSLATE)
    assert status(frame) == "3:3  listening"
    frame.assert_ok()


def test_a_tilt_before_any_answer_does_nothing(frame):
    voice(frame)
    frame.clear_sent()
    frame.tilt(-1)
    frame.tilt(1)
    assert not frame.sent(TRANSLATE)
    frame.assert_ok()


def test_a_tilt_right_back_at_the_end_follows_again(frame):
    scrolled_back(frame)
    frame.clear_sent()
    frame.tilt(1)
    assert asks(frame) == [(2, 1, 0, 4)]
    window(frame, 1, 6, 10, 1, log(6, 4))
    assert status(frame) == "10:10  listening"
    frame.assert_ok()


def test_lines_held_scroll_without_asking(frame):
    voice(frame)
    window(frame, 1, 133, 137, 1, log(133, 4))
    frame.tilt(-1)                             # top 130: asks 126..133
    window(frame, 1, 126, 137, 0, log(126, 8))
    frame.tilt(-1)                             # top 127: held
    frame.clear_sent()
    frame.advance(6)
    assert not frame.sent(TRANSLATE)
    assert "line 127" in frame.screen_text()
    assert status(frame) == "131:137  listening  ^"
    frame.tilt(1)                              # top 130: held too
    assert not frame.sent(TRANSLATE)
    assert status(frame) == "134:137  listening  ^"
    frame.assert_ok()


def test_reading_back_a_push_only_counts_the_lines(frame):
    scrolled_back(frame)
    window(frame, 1, 7, 11, 1, log(7, 4))
    text = frame.screen_text()
    assert "line 3" in text and "line 10" not in text
    assert status(frame) == "7:11  listening  ^"
    frame.assert_ok()


def test_an_answer_no_longer_waited_on_is_dropped(frame):
    scrolled_back(frame)
    before = frame.screen_text()
    window(frame, 1, 2, 10, 0, log(2, 8, "E"))
    assert frame.screen_text() == before
    frame.assert_ok()


def test_a_short_answer_asks_for_the_screen_itself(frame):
    voice(frame)
    window(frame, 1, 6, 10, 1, log(6, 4))
    frame.tilt(-1)                             # asks 0..7 for 3..6
    frame.clear_sent()
    window(frame, 1, 0, 10, 0, log(0, 4))      # only 0..3
    frame.advance(0.5)
    assert asks(frame) == [(1, 1, 3, 4)]
    frame.assert_ok()


def test_n_while_reading_back_drops_the_pending_lines(frame):
    voice(frame)
    window(frame, 1, 6, 10, 1, log(6, 4))
    frame.tilt(-1)
    window(frame, 1, 0, 10, 0, log(0, 5) + ["P|being heard"] + log(6, 2))
    assert "being heard" in frame.screen_text()
    frame.clear_sent()
    frame.call("translate", "n:1:11")
    frame.advance(0.5)
    assert asks(frame) == [(1, 1, 0, 8)]       # the screen again
    assert status(frame).startswith("7:11")
    frame.assert_ok()


def test_n_while_reading_back_keeps_finished_lines(frame):
    scrolled_back(frame)
    frame.clear_sent()
    frame.call("translate", "n:1:12")
    frame.advance(6)
    assert not frame.sent(TRANSLATE)
    assert status(frame) == "7:12  listening  ^"
    frame.assert_ok()


# ---------------------------------------------------------------- Photo

def test_photo_asks_for_the_tail_and_does_not_listen(frame):
    photo_mode(frame)
    assert asks(frame) == [(2, 0, 0, 4)]
    assert not frame.sent(REC_START)
    assert not red_dot(frame)
    window(frame, 1, 0, 0, 1)
    assert "tap = photo" in frame.screen_text()
    assert status(frame) == "-  tap = photo"
    frame.screenshot("translate-photo")
    frame.assert_ok()


@PHOTO_HEAP
def test_a_tap_in_photo_sends_a_photo_to_read(frame):
    photo_mode(frame)
    window(frame, 1, 0, 0, 1)
    frame.clear_sent()
    frame.tap(1)
    frame.advance(3)
    assert frame.sent(PHOTO_FROM) == [bytes([PHOTO_FROM, 255])]
    shots = photos(frame)
    assert len(shots) == 1
    from io import BytesIO
    from PIL import Image
    assert Image.open(BytesIO(shots[0])).size == (720, 720)
    assert frame.emu._camera_awake             # on until Translate closes
    frame.tap(2)
    assert not frame.emu._camera_awake
    frame.assert_ok()


def test_the_mode_picked_is_kept(frame):
    photo_mode(frame)
    assert "translate.mode=photo" in frame.emu.files.path(
        "prefs.txt").read_text()
    frame.tap(2)                               # the chooser
    assert cursor_row(frame) == 1
    frame.tap(2)                               # the menu
    frame.open_app("translate")
    assert cursor_row(frame) == 1
    frame.tilt(1)
    frame.tap(1)                               # Voice again
    frame.tap(2)
    frame.tap(2)
    frame.open_app("translate")
    assert cursor_row(frame) == 0
    frame.assert_ok()


@PHOTO_HEAP
def test_a_camera_that_fails_says_so(frame):
    photo_mode(frame)
    window(frame, 1, 0, 0, 1)
    lua(frame, "glaz_req = require; require = function(n) "
               "if n == 'glaz_photo' then error('broken') end "
               "return glaz_req(n) end")
    frame.clear_sent()
    frame.tap(1)
    assert status(frame) == "-  no camera"
    assert not frame.sent(PHOTO_FROM)
    lua(frame, "require = glaz_req")
    frame.tap(1)
    frame.advance(3)
    assert photos(frame)
    assert status(frame) == "-  tap = photo"
    frame.assert_ok()


# ---------------------------------------------------------------- trouble

def test_with_no_phone_it_says_so(frame):
    frame.open_app("translate")
    frame.emu.connected = False
    frame.clear_sent()
    frame.tap(1)
    assert status(frame) == "-  no phone"
    assert not frame.sent()
    assert not frame.emu._mic_on
    assert not red_dot(frame)
    frame.screenshot("translate-no-phone")
    frame.emu.connected = True
    frame.advance(1)
    assert asks(frame) == [(2, 0, 0, 4)]         # asked once the link is up
    assert status(frame) == "-  paused"
    frame.assert_ok()


def test_with_no_phone_photo_takes_none(frame):
    photo_mode(frame)
    window(frame, 1, 0, 0, 1)
    frame.emu.connected = False
    frame.clear_sent()
    frame.tap(1)
    frame.advance(2)
    assert status(frame) == "-  no phone"
    assert not frame.sent()
    frame.assert_ok()


def test_the_link_lost_and_back_asks_again(frame):
    voice(frame)
    window(frame, 1, 0, 2, 1, log(0, 2))
    frame.emu.connected = False
    frame.advance(1)
    assert status(frame) == "2:2  no phone"
    assert not frame.emu._mic_on
    assert not red_dot(frame)
    frame.emu.connected = True
    frame.clear_sent()
    frame.advance(1)
    assert asks(frame) == [(2, 1, 0, 4)]
    assert status(frame) == "2:2  paused"
    frame.assert_ok()


def test_the_link_lost_while_reading_back_asks_for_the_screen(frame):
    scrolled_back(frame)
    frame.emu.connected = False
    frame.advance(1)
    frame.emu.connected = True
    frame.clear_sent()
    frame.advance(1)
    assert asks(frame) == [(1, 1, 0, 8)]
    frame.assert_ok()


def test_a_microphone_that_will_not_start_says_so(frame):
    frame.open_app("translate")
    lua(frame, "frame.microphone.start = function() error('no mic') end")
    frame.clear_sent()
    frame.tap(1)
    assert not frame.sent(REC_START)
    assert status(frame) == "-  no microphone"
    assert not red_dot(frame)
    frame.assert_ok()


def test_when_rec_start_cannot_be_sent_the_microphone_stops(frame):
    frame.open_app("translate")
    lua(frame, "glaz_send = frame.bluetooth.send; frame.bluetooth.send = "
               "function(s) if s:byte(1) == 0x1F then error('busy') end "
               "return glaz_send(s) end")
    frame.clear_sent()
    frame.tap(1)
    assert status(frame) == "-  no microphone"
    assert not frame.emu._mic_on
    frame.assert_ok()


def test_what_the_link_cannot_take_is_counted_lost(frame):
    voice(frame)
    window(frame, 1, 0, 0, 1)
    lua(frame, "glaz_send = frame.bluetooth.send; frame.bluetooth.send = "
               "function(s) if s:byte(1) == 5 then error('busy') end "
               "return glaz_send(s) end")
    frame.emu.mic_data.extend(bytes(3 * 1024))
    frame.advance(5)
    assert status(frame) == "-  listening  lost 3K"
    assert not frame.sent(AUDIO)
    frame.screenshot("translate-lost")
    lua(frame, "frame.bluetooth.send = glaz_send")
    frame.tap(1)
    frame.tap(1)                                 # listening again: from 0
    assert "lost" not in status(frame)
    frame.assert_ok()


# The Lua console (glaz_lua) compiled over the running app: source with
# its debug information leaves it no room here by a few hundred bytes;
# Frame's bytecode has it (docs/TESTING.md, "Memory")
@pytest.mark.heap(2)
def test_a_blip_the_glasses_only_saw_in_a_send_listens_again(frame):
    voice(frame)
    window(frame, 1, 0, 2, 1, log(0, 2))
    # one AUDIO packet fails all its tries, and the link is down just then
    lua(frame, "glaz_n = 20; glaz_send = frame.bluetooth.send; "
               "glaz_conn = frame.bluetooth.is_connected; "
               "frame.bluetooth.send = function(s) "
               "if s:byte(1) == 5 and glaz_n > 0 then glaz_n = glaz_n - 1 "
               "if glaz_n == 0 then glaz_drop = true end error('busy') end "
               "return glaz_send(s) end; "
               "frame.bluetooth.is_connected = function() "
               "if glaz_drop then glaz_drop = false return false end "
               "return glaz_conn() end")
    frame.clear_sent()
    frame.emu.mic_data.extend(bytes(137))
    frame.advance(1)
    codes = [m[0] for m in frame.sent() if m[0] != AUDIO]
    assert codes == [TRANSLATE, AUDIO_END, REC_START]
    assert asks(frame) == [(2, 1, 0, 4)]
    assert frame.sent(REC_START) == [bytes([REC_START, 16, 8, 2])]
    assert status(frame) == "2:2  listening"
    assert red_dot(frame)
    frame.assert_ok()


def test_less_than_a_kilobyte_lost_shows_and_clears(frame):
    voice(frame)
    window(frame, 1, 0, 0, 1)
    lua(frame, "glaz_send = frame.bluetooth.send; frame.bluetooth.send = "
               "function(s) if s:byte(1) == 5 then error('busy') end "
               "return glaz_send(s) end")
    frame.emu.mic_data.extend(bytes(137))
    frame.advance(1)
    assert status(frame) == "-  listening  lost 0K"
    lua(frame, "frame.bluetooth.send = glaz_send")
    frame.tap(1)
    frame.tap(1)
    assert status(frame) == "-  listening"
    frame.assert_ok()


BLIP = ("glaz_n = 20; glaz_send = frame.bluetooth.send; "
        "glaz_conn = frame.bluetooth.is_connected; "
        "frame.bluetooth.send = function(s) "
        "if s:byte(1) == 5 and glaz_n > 0 then glaz_n = glaz_n - 1 "
        "if glaz_n == 0 then glaz_drop = true end error('busy') end "
        "return glaz_send(s) end; "
        "frame.bluetooth.is_connected = function() "
        "if glaz_drop then glaz_drop = false return false end "
        "return glaz_conn() end")


# BLIP installs wrappers after ~1000 s of Voice: source + part needs room
# the emulator's tighter heap does not leave (docs/TESTING.md, "Memory")
@PHOTO_HEAP
def test_listening_again_after_a_blip_keeps_the_30_minutes(frame):
    voice(frame)
    window(frame, 1, 0, 0, 1)
    frame.advance(1000)
    lua(frame, BLIP)
    frame.emu.mic_data.extend(bytes(137))
    frame.advance(1)
    assert frame.sent(REC_START)[-1] == bytes([REC_START, 16, 8, 2])
    frame.clear_sent()
    frame.advance(790)                           # about 1792 s since the tap
    assert not frame.sent(AUDIO_END)
    frame.advance(15)
    assert frame.sent(AUDIO_END)
    assert status(frame) == "-  paused (30 min)"
    frame.assert_ok()


# ---------------------------------------------------------------- leaving



def test_another_app_opened_while_listening_ends_it(frame):
    voice(frame)
    window(frame, 137, 0, 0, 1)
    frame.clear_sent()
    frame.open_app("stopwatch")
    assert frame.sent(AUDIO_END)
    assert asks(frame) == [(0, 137, 0, 0)]
    assert not frame.emu._mic_on
    assert not red_dot(frame)
    assert not frame.sent(APP_BACKGROUND)      # it sleeps, not runs on
    frame.assert_ok()


@PHOTO_HEAP
def test_photo_left_alone_closes_and_the_camera_sleeps(frame):
    photo_mode(frame)
    window(frame, 1, 0, 0, 1)
    frame.tap(1)
    frame.advance(3)
    assert frame.emu._camera_awake
    frame.clear_sent()
    frame.advance(65)                          # nothing keeps it busy
    assert frame.sent(APP_STOP)
    assert asks(frame) == [(0, 1, 0, 0)]
    assert not frame.emu._camera_awake
    frame.assert_ok()


def test_a_double_tap_with_the_link_down_sends_nothing(frame):
    voice(frame)
    window(frame, 1, 0, 0, 1)
    frame.emu.connected = False
    frame.clear_sent()
    frame.tap(2)
    assert not frame.sent()
    assert not frame.emu._mic_on
    assert cursor_row(frame) == 0
    assert "no phone" not in frame.screen_text()
    frame.emu.connected = True
    frame.advance(1)
    assert not frame.sent(TRANSLATE)             # the chooser asks nothing
    frame.assert_ok()


def test_leaving_a_mode_clears_the_phones_note(frame):
    voice(frame)
    window(frame, 1, 0, 0, 1)
    frame.call("translate", "s:downloading en>ru..")
    frame.tap(2)
    assert "downloading" not in frame.screen_text()
    frame.tap(1)
    window(frame, 1, 0, 0, 1)
    assert status(frame) == "-  listening"
    frame.assert_ok()


# ---------------------------------------------------------------- more paths

def test_photo_scrolls_back_as_voice_does(frame):
    photo_mode(frame)
    window(frame, 1, 6, 10, 1, log(6, 4))
    frame.clear_sent()
    frame.remote(2, 255)                       # the phone's remote, back
    assert asks(frame) == [(1, 1, 0, 8)]
    window(frame, 1, 0, 10, 0, log(0, 8))
    assert status(frame) == "7:10  tap = photo  ^"
    frame.clear_sent()
    frame.remote(2, 1)                         # and on, to the end
    assert asks(frame) == [(2, 1, 0, 4)]
    frame.assert_ok()


def test_scrolling_back_with_no_answer_asks_again(frame):
    voice(frame)
    window(frame, 1, 6, 10, 1, log(6, 4))
    frame.tilt(-1)
    frame.clear_sent()
    frame.advance(4)
    assert not frame.sent(TRANSLATE)
    frame.advance(1.5)
    assert asks(frame) == [(1, 1, 0, 8)]
    frame.assert_ok()


def test_a_tilt_right_short_of_the_end_asks_for_lines_not_held(frame):
    voice(frame)
    window(frame, 1, 133, 137, 1, log(133, 4))
    frame.tilt(-1)                             # top 130
    window(frame, 1, 126, 137, 0, log(126, 8))
    frame.tilt(-1)                             # top 127, held
    frame.tilt(-1)                             # top 124: asks 120..127
    window(frame, 1, 120, 137, 0, log(120, 8))
    assert status(frame) == "128:137  listening  ^"
    frame.clear_sent()
    frame.tilt(1)                              # top 127: 128..130 not held
    assert asks(frame) == [(1, 1, 123, 8)]
    assert "loading.." in frame.screen_text()
    frame.assert_ok()


def test_a_new_session_while_reading_back_follows_its_end(frame):
    scrolled_back(frame)
    window(frame, 2, 0, 2, 0, ["T|137", "T|138"])
    text = frame.screen_text()
    assert "137" in text and "line 3" not in text
    assert status(frame) == "2:2  listening"
    frame.assert_ok()


def test_a_shorter_log_drops_the_lines_past_its_end(frame):
    scrolled_back(frame)                       # 0..7 held, 3..6 shown
    frame.call("translate", "n:1:5")
    frame.advance(0.5)
    text = frame.screen_text()
    assert "line 3" in text and "line 4" in text
    assert "line 5" not in text and "line 6" not in text
    assert status(frame) == "5:5  listening  ^"
    frame.assert_ok()


def test_x_in_photo_only_shows_the_text(frame):
    photo_mode(frame)
    window(frame, 1, 0, 0, 1)
    frame.clear_sent()
    frame.call("translate", "x:Translate is off on phone")
    assert not frame.sent(AUDIO_END)
    assert status(frame) == "-  Translate is off on phone"
    frame.assert_ok()


def test_the_bits_setting_counts_from_the_next_listen(frame):
    voice(frame)
    window(frame, 1, 0, 0, 1)
    frame.settings({"translate.bits": "8"})
    frame.clear_sent()
    frame.advance(1)
    assert not frame.sent(REC_START)
    frame.tap(1)
    frame.tap(1)
    assert frame.sent(REC_START) == [bytes([REC_START, 8, 8, 2])]
    assert frame.emu._mic_fmt == (8000, 8)
    frame.assert_ok()


def test_a_microphone_that_fails_to_read_keeps_listening(frame):
    voice(frame)
    window(frame, 1, 0, 0, 1)
    lua(frame, "frame.microphone.read = function() error('dma') end")
    frame.clear_sent()
    frame.advance(2)
    assert not frame.sent(AUDIO)
    assert status(frame) == "-  listening"
    assert red_dot(frame)
    frame.assert_ok()


def test_with_no_phone_in_photo_the_link_back_clears_it(frame):
    photo_mode(frame)
    window(frame, 1, 0, 0, 1)
    frame.emu.connected = False
    frame.tap(1)
    assert status(frame) == "-  no phone"
    frame.emu.connected = True
    frame.clear_sent()
    frame.advance(1)
    assert status(frame) == "-  tap = photo"
    assert asks(frame) == [(2, 1, 0, 4)]
    frame.assert_ok()


def test_the_longest_status_fits_the_screen():
    # Frame's text() drops every glyph past x = 640: the end of the status,
    # 'lost NK', must not be the part that goes (display.c)
    from frame_emulator.display import Fonts, WIDTH
    glyphs = Fonts.get().glyphs
    status = "137:137  listening  ^  lost 137K"
    x = 60                                       # LEFT_X in glaz.frame.lua
    for c in status:
        x += glyphs[ord(c)][0] + 4
    assert x - 4 <= WIDTH


# ---------------------------------------------------------------- memory

def test_streamed_sound_is_let_go_of_packet_by_packet(frame):
    """The most Lua heap in use while 4 s of sound are sent, 64 KB, stays
    near what it was: each packet goes as it is sent (docs/PROTOCOL.md,
    "Memory on the frame")."""
    voice(frame)
    lua(frame, "peak = 0\n"
                 "local real = frame.bluetooth.send\n"
                 "frame.bluetooth.send = function(d)\n"
                 "  peak = math.max(peak, collectgarbage('count'))\n"
                 "  return real(d)\n"
                 "end")
    base = float(lua(frame, "collectgarbage('collect') "
                              "print(collectgarbage('count'))")[1:].split()[0])
    frame.emu.mic_data.extend(b"\x01\x37" * 8000 * 4)
    frame.advance(5)
    peak = float(lua(frame, "print(peak)")[1:].split()[0])
    # 77 KB above it at its peak before the steps, 14 KB with them
    assert peak - base < 24                      # KB


# ---------------------------------------------------------------- edges

def test_a_tap_before_the_log_came_pauses(frame):
    voice(frame)
    frame.clear_sent()
    frame.tap(1)                               # the tail not here yet
    assert frame.sent(AUDIO_END)
    assert not frame.emu._mic_on
    window(frame, 1, 0, 0, 1)                  # the answer, after
    assert "paused, tap to listen" in frame.screen_text()
    assert status(frame) == "-  paused"
    assert asks(frame) == []                   # nothing asked again
    frame.assert_ok()


def test_four_lines_are_one_screen_five_scroll_back(frame):
    voice(frame)
    window(frame, 1, 0, 4, 1, log(0, 4))
    frame.clear_sent()
    frame.tilt(-1)                             # all of it on screen
    assert not frame.sent(TRANSLATE)
    assert status(frame) == "4:4  listening"
    window(frame, 1, 1, 5, 1, log(1, 4))       # one more: line 0 above
    frame.tilt(-1)
    assert asks(frame) == [(1, 1, 0, 8)]
    window(frame, 1, 0, 5, 0, log(0, 5))
    assert "line 0" in frame.screen_text()
    assert status(frame) == "4:5  listening  ^"
    frame.assert_ok()


def test_the_same_push_twice_changes_nothing(frame):
    voice(frame)
    window(frame, 1, 133, 137, 1, log(133, 4))
    before = frame.screen_text()
    frame.clear_sent()
    window(frame, 1, 133, 137, 1, log(133, 4))
    frame.advance(6)
    assert frame.screen_text() == before
    assert not frame.sent(TRANSLATE)
    frame.assert_ok()


def test_the_last_session_and_the_longest_log(frame):
    """sess is a byte, 1 to 255, and line numbers two: both at their
    highest go back to the phone as they came."""
    voice(frame)
    window(frame, 255, 65531, 65535, 1, log(65531, 4))
    assert status(frame) == "65535:65535  listening"
    frame.clear_sent()
    frame.tilt(-1)
    assert asks(frame) == [(1, 255, 65524, 8)]
    frame.call("translate", "n:255:65535")
    frame.clear_sent()
    frame.tap(2)
    assert asks(frame) == [(0, 255, 0, 0)]
    frame.assert_ok()


def test_a_full_window_in_cyrillic_split_over_packets(frame):
    """900 bytes, as the phone sends at most: Bluetooth cuts it every 200
    bytes, inside a letter too; the frame put it together first."""
    voice(frame)
    lines = [f"S|перевод номер {i}: доброе утро" for i in range(137, 153)]
    arg = "w:1:0:16:1\n" + "\n".join(lines)
    assert 800 < len(arg.encode()) <= 900
    raw = b"translate\n" + arg.encode()          # MODULE_CALL's payload
    assert any(0x80 <= raw[n] < 0xC0 for n in range(200, len(raw), 200))
    frame.call("translate", arg)
    frame.advance(0.3)
    rows = [t.text for t in sorted(frame.texts(), key=lambda t: t.y)
            if TOP_Y <= t.y < STATUS_Y]
    assert rows == [l[2:] for l in lines[-4:]]
    assert status(frame) == "16:16  listening"
    frame.assert_ok()


def test_a_mode_it_does_not_know_is_voice(tmp_path):
    g = Glasses("frame", tmp_path / "frame")
    (g.sandbox / "prefs.txt").write_text("translate.mode=137")
    try:
        g.start()
        g.set_clock()
        g.open_app("translate")
        assert cursor_row(g) == 0
        g.tap(1)
        assert g.sent(REC_START)
        assert "translate.mode=voice" in (g.sandbox / "prefs.txt").read_text()
        g.assert_ok()
    finally:
        g.stop()


def test_scrolling_back_twice_before_an_answer_takes_the_last(frame):
    voice(frame)
    window(frame, 1, 133, 137, 1, log(133, 4))
    frame.clear_sent()
    frame.tilt(-1)                             # top 130: asks from 126
    frame.tilt(-1)                             # top 127: asks from 123
    assert asks(frame) == [(1, 1, 126, 8), (1, 1, 123, 8)]
    window(frame, 1, 126, 137, 0, log(126, 8))   # the first, late
    assert "loading.." in frame.screen_text()
    window(frame, 1, 123, 137, 0, log(123, 8))
    text = frame.screen_text()
    assert "line 127" in text and "line 130" in text
    assert "line 131" not in text
    frame.assert_ok()

def test_halo_photo_to_read_is_high_and_never_denoised(halo):
    halo.settings({"photo.denoise": "on"})     # Camera's, not Translate's
    photo_mode(halo)
    window(halo, 1, 0, 0, 1)
    halo.clear_sent()
    halo.tap(1)
    halo.advance(3)
    assert halo.sent(PHOTO_FROM) == [bytes([PHOTO_FROM, 255])]
    assert len(photos(halo)) == 1
    assert halo.emu.captures[-1] == (
        "HIGH", ("debayer_2x2", "correct_black_level",
                 "correct_white_balance", "jpeg_encode"))
    halo.assert_ok()


def test_halo_opens_chooser(halo):
    halo.clear_sent()
    halo.open_app("translate")
    assert halo.sent(APP_START)
    text = halo.screen_text()
    assert "Voice" in text or "Photo" in text or "tap = pick" in text
    halo.assert_ok()
