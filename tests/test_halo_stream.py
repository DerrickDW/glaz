"""Halo's thin client (docs/HALO.md, "Thin client"): the apps the phone
streams. Upload leaves a one-line stub in place of each, so the menu lists
it; opened, its stand-in asks for it piece by piece (APP_FETCH), the
pieces come as MODULE_CALLs to it, and it is held in memory while it runs
and let go when it stops (glaz/glaz_stream.halo.lua, docs/PROTOCOL.md,
"Streamed apps"). Frame takes no part: the phone never streams to it, and
nothing of it is in glaz.lua.
"""
import struct

import pytest

from glasses import (APP_BACKGROUND, APP_FETCH, APP_START, APP_STOP,
                     LOCATION_GET, LUA_EVAL, LUA_RESULT, MODULE_CALL,
                     PHOTO_TAKE, Glasses)
from sandbox import files

ASSIST = 0x04          # Assistant asks for the chats (apps/assistant)
PIECE = 3 * 1024       # what the phone sends in one piece (app_stream.dart)
CODE = b"\0"           # a MODULE_CALL arg that is a piece


def code(name: str) -> bytes:
    """An app's files as the phone sends them: its Halo part, then the
    module, '>s1s4' name and text each; an empty part stays behind."""
    staged = files("halo")
    out = b""
    for f in (f"{name}.halo.lua", f"{name}.lua"):
        if f in staged:
            text = staged[f].read_bytes()
            out += struct.pack(">B", len(f)) + f.encode()
            out += struct.pack(">I", len(text)) + text
    return out


def piece(name: str, i: int, have: bool = True) -> bytes:
    """A MODULE_CALL with piece i: 'name\\n', CODE, '>HH' piece and pieces,
    then the piece; a piece count of 0 when the phone has no such app."""
    whole = code(name) if have else b""
    n = -(-len(whole) // PIECE)
    return (name.encode() + b"\n" + CODE + struct.pack(">HH", i, n)
            + whole[i * PIECE:(i + 1) * PIECE])


def stub(name: str, label: str) -> str:
    """What Upload writes in place of an app it streams (upload.dart)."""
    return f"return require('glaz_stream')('{name}','{label}')\n"


class Phone:
    """The phone's part (AppStream in app_stream.dart): answers every
    APP_FETCH it has not answered yet with the piece asked for."""

    def __init__(self, g):
        self.g = g
        self.answered = 0

    def fetches(self):
        return [(struct.unpack(">H", m[1:3])[0], m[3:].decode())
                for m in self.g.sent(APP_FETCH)]

    def serve(self, have=True):
        while True:
            asks = self.fetches()[self.answered:]
            if not asks:
                return
            for i, name in asks:
                self.answered += 1
                self.g.send(MODULE_CALL, piece(name, i, have))
                self.g.advance(0.1)


STREAMED = {"assistant": "Assistant", "translate": "Translate"}


def halo_with_stubs(tmp_path, streamed=STREAMED):
    """Halo as Upload leaves it with those apps streamed: a stub each in
    place of their files."""
    g = Glasses("halo", tmp_path / "halo")
    for name, label in streamed.items():
        (g.sandbox / f"{name}.halo.lua").unlink(missing_ok=True)
        (g.sandbox / f"{name}.lua").write_text(stub(name, label))
    g.start()
    g.set_clock()
    return g


@pytest.fixture
def halo(tmp_path):
    g = halo_with_stubs(tmp_path)
    yield g
    g.stop()


def lua(g, source: str) -> str:
    """Lua run in the app, as the phone's console runs it (LUA_EVAL)."""
    g.send(LUA_EVAL, b"\x07" + source.encode())
    g.advance(0.3)
    return g.joined(LUA_RESULT)[-1][1].decode("latin-1")


def apps_menu(g):
    g.tap(2)                                     # the menu, at the root
    g.tap(1)                                     # Apps
    return g.screen_text()


def test_the_streamed_apps_are_in_the_menu_with_the_others(halo):
    text = apps_menu(halo)
    assert "Assistant" in text and "Translate" in text
    assert "Notificatio" in text                 # in a file
    assert not halo.sent(APP_FETCH)              # listed, not fetched
    halo.assert_ok()


def test_opening_one_fetches_it_and_runs_it(halo):
    phone = Phone(halo)
    halo.open_app("assistant")
    assert phone.fetches() == [(0, "assistant")]
    assert "loading 0/?" in halo.screen_text()
    assert not halo.sent(ASSIST)                 # not running yet
    phone.serve()
    halo.advance(0.5)
    pieces = -(-len(code("assistant")) // PIECE)
    assert pieces > 1                            # more than one piece
    assert phone.fetches() == [(i, "assistant") for i in range(pieces)]
    # the app itself, asking the phone for its chats
    assert struct.pack(">BBHH", ASSIST, 1, 0, 0) in halo.sent(ASSIST)
    assert "loading.." in halo.screen_text()
    assert lua(halo, "return require('assistant').streamed") == "+nil"
    halo.assert_ok()


def test_picked_in_the_menu_it_comes_the_same_way(halo):
    phone = Phone(halo)
    apps_menu(halo)
    halo.tap(1)                                  # Assistant, the first
    assert phone.fetches() == [(0, "assistant")]
    phone.serve()
    halo.advance(0.5)
    assert halo.sent(ASSIST)
    halo.assert_ok()


def test_closing_it_lets_go_of_its_code(halo):
    phone = Phone(halo)
    halo.open_app("assistant")
    phone.serve()
    halo.advance(0.5)
    real = "return require('assistant').mode"
    assert lua(halo, real) == '+"app"'
    halo.tap(2)                                  # back to the menu
    assert halo.sent(APP_STOP)
    # the stub again, whose stand-in has no mode of the app's own
    assert lua(halo, "return require('assistant').period") == "+0.05"
    # opened again, it is fetched again
    halo.open_app("assistant")
    assert phone.fetches()[-1] == (0, "assistant")
    halo.assert_ok()


def test_its_memory_goes_with_it(halo):
    def kb():
        return float(lua(halo, "collectgarbage('collect') "
                               "return collectgarbage('count')")[1:])

    phone = Phone(halo)

    def opened():
        halo.open_app("assistant")
        phone.serve()
        halo.advance(0.5)

    # once first: what the app leaves once it has run, as from a file
    opened()
    halo.tap(2)
    halo.tap(2)
    before = kb()
    opened()
    assert kb() > before + 10                    # its source and code
    halo.tap(2)
    halo.tap(2)                                  # the menu, then blank
    assert kb() < before + 3
    halo.assert_ok()


def test_the_arg_it_was_opened_with_reaches_it(halo):
    phone = Phone(halo)
    halo.open_app("assistant", "e:No agent\nset")  # the phone wraps it
    phone.serve()
    halo.advance(0.5)
    assert len(halo.sent(APP_START)) == 1        # it became the app
    assert "No agent\nset" in halo.screen_text()
    assert not halo.sent(ASSIST)                 # no chats asked for
    halo.assert_ok()


ANSWER = "t:0:2:1\nQ|What is 137 times 2\nA|It is 274"
REC_DROP = 0x10


@pytest.mark.parametrize("wait", [5, 200])
def test_an_answer_that_takes_minutes_reaches_it(halo, wait):
    # a server on the phone itself (AI Edge Gallery's, Gemma) can think for
    # minutes: the streamed Assistant waits, and shows the answer
    phone = Phone(halo)
    halo.open_app("assistant")
    phone.serve()
    halo.advance(0.5)
    halo.call("assistant", "c:0\n9|Weather today")
    halo.advance(0.3)
    halo.tap(1)                                  # New chat: listening
    halo.advance(3)
    halo.tap(1)                                  # asked
    halo.call("assistant", "t:1:1:1\nQ|What is 137 times 2")
    halo.advance(wait)
    assert "thinking.." in halo.screen_text()
    halo.open_app("assistant", ANSWER)           # as the phone sends it
    assert "It is 274" in halo.screen_text()
    assert not halo.sent(REC_DROP) and not halo.sent(APP_STOP)
    halo.assert_ok()


@pytest.mark.parametrize("idle", [70, 400])
def test_an_answer_opens_it_from_a_dark_screen(halo, idle):
    # asked on the phone, or the glasses went dark while it thought
    phone = Phone(halo)
    halo.advance(idle)
    halo.open_app("assistant", ANSWER)
    phone.serve()
    halo.advance(0.5)
    assert "It is 274" in halo.screen_text()
    halo.assert_ok()


def test_without_the_phone_it_says_so(halo):
    halo.emu._bluetooth._connected = False
    halo.open_app("translate")
    assert "needs phone" in halo.screen_text()
    assert not halo.sent(APP_FETCH)
    halo.assert_ok()


def test_a_tap_tries_again_once_the_phone_is_back(halo):
    halo.emu._bluetooth._connected = False
    halo.open_app("assistant")
    assert "needs phone" in halo.screen_text()
    halo.emu._bluetooth._connected = True
    halo.tap(1)
    phone = Phone(halo)
    assert phone.fetches() == [(0, "assistant")]
    phone.serve()
    halo.advance(0.5)
    assert halo.sent(ASSIST)
    halo.assert_ok()


def test_no_answer_is_given_up_on(halo):
    halo.open_app("assistant")
    halo.advance(11)
    assert "no answer" in halo.screen_text()
    halo.assert_ok()


def test_an_app_the_phone_does_not_have(halo):
    halo.open_app("assistant")
    Phone(halo).serve(have=False)
    halo.advance(0.5)
    assert "not on phone" in halo.screen_text()
    halo.assert_ok()


def test_a_piece_out_of_turn_or_a_call_for_the_app_is_dropped(halo):
    phone = Phone(halo)
    halo.open_app("assistant")
    halo.send(MODULE_CALL, piece("assistant", 1))
    halo.advance(0.2)
    halo.call("assistant", "listen")             # for the app, not here yet
    halo.advance(0.2)
    assert "loading 0/?" in halo.screen_text()
    phone.serve()
    halo.advance(0.5)
    assert halo.sent(ASSIST)
    halo.assert_ok()


# ------------------------------------------- small apps that need the phone

# Streamed whatever their size (haloStreamedAlways in upload.dart): each
# does nothing without the phone, so a file of its own on Halo only takes
# room. What each does first, once it is here.
NOTICES_GET, PHOTO_FROM, PHOTO_END = 0x0E, 0x1A, 0x08
NEEDS_PHONE = {"notifications": "Notifications", "weather": "Weather",
               "photo": "Camera", "timeseries": "Time series"}


@pytest.fixture
def needs_phone(tmp_path):
    g = halo_with_stubs(tmp_path, NEEDS_PHONE)
    yield g
    g.stop()


def opened(g, name):
    phone = Phone(g)
    g.open_app(name)
    assert phone.fetches()[:1] == [(0, name)]
    phone.serve()
    g.advance(0.5)
    return phone


def test_the_small_apps_that_need_the_phone_are_stubs(needs_phone):
    for name in NEEDS_PHONE:
        assert not (needs_phone.sandbox / f"{name}.halo.lua").exists()
        stub_file = needs_phone.sandbox / f"{name}.lua"
        assert len(stub_file.read_bytes()) <= 64, name  # littlefs inline
    needs_phone.assert_ok()


def test_notifications_streamed_asks_for_the_list(needs_phone):
    opened(needs_phone, "notifications")
    assert needs_phone.sent(NOTICES_GET)
    needs_phone.call("notifications", "l:0:1\n137|Hi")
    needs_phone.advance(0.3)
    assert "> Hi" in needs_phone.screen_text()
    needs_phone.assert_ok()


def test_weather_streamed_asks_where_the_phone_is(needs_phone):
    opened(needs_phone, "weather")
    assert needs_phone.sent(LOCATION_GET)
    needs_phone.assert_ok()


def test_camera_streamed_shoots(needs_phone):
    opened(needs_phone, "photo")
    assert "tap = photo" in needs_phone.screen_text()
    needs_phone.clear_sent()
    needs_phone.tap(1)
    needs_phone.advance(3)
    assert needs_phone.sent(PHOTO_FROM)
    assert bytes([PHOTO_END]) in needs_phone.sent()
    needs_phone.assert_ok()


def test_a_streamed_series_shoots_on_in_the_background(needs_phone):
    opened(needs_phone, "timeseries")
    needs_phone.tap(1, settle=0.8)               # start
    needs_phone.advance(2)
    needs_phone.tap(2)                           # leave it running
    assert needs_phone.sent(APP_BACKGROUND)
    assert not needs_phone.sent(APP_STOP)
    needs_phone.clear_sent()
    needs_phone.advance(20)
    assert len(needs_phone.sent(PHOTO_FROM)) >= 4  # every 4 s
    # its code still held: back on screen without fetching it again
    needs_phone.open_app("timeseries")
    assert "sent " in needs_phone.screen_text()
    assert not needs_phone.sent(APP_FETCH)
    needs_phone.assert_ok()


def test_the_phones_shutter_needs_no_camera_app(needs_phone):
    # glaz_photo and glaz_cam stay on Halo: the remote's photo still works
    needs_phone.clear_sent()
    needs_phone.send(PHOTO_TAKE, struct.pack(">HB", 512, 3))
    needs_phone.advance(3)
    assert needs_phone.sent(PHOTO_FROM)
    assert not needs_phone.sent(APP_FETCH)
    needs_phone.assert_ok()


@pytest.mark.parametrize("name", sorted(NEEDS_PHONE))
def test_without_the_phone_each_says_so(needs_phone, name):
    needs_phone.emu._bluetooth._connected = False
    needs_phone.open_app(name)
    assert "needs phone" in needs_phone.screen_text()
    needs_phone.assert_ok()


def test_frame_takes_no_part(frame):
    assert "glaz_stream.halo.lua" not in files("frame")
    assert lua(frame, "return glaz_hold") == "+nil"
    frame.open_app("assistant")
    assert not frame.sent(APP_FETCH)
    assert frame.sent(ASSIST)                    # its own file
    frame.assert_ok()
