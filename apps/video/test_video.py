"""Apps > Video (apps/video/video.lua): a rough clip, JPEG frames sent one
after another while it records. Halo only (video.halo.lua; no Frame part),
and streamed from the phone by default (docs/HALO.md, "Thin client"). A
tap starts and stops; VIDEO [0x34, 1] and [0x34, 0] mark the clip, each
frame is PHOTO_FROM [0x1A, 254] and the photo's 0x07 / 0x08 chunks.
"""
import io

import pytest
from PIL import Image

from glasses import APP_BACKGROUND, APP_FETCH, APP_STOP, has_module
from test_halo_stream import Phone, halo_with_stubs, lua

pytestmark = pytest.mark.module("video")

VIDEO, PHOTO_FROM, CHUNK, END = 0x34, 0x1A, 0x07, 0x08
FRAME = 254
APP_TIMEOUT = 60     # glaz.lua: an 'app' module left alone this long closes


def frames(g) -> list[bytes]:
    """The frames sent so far, each a JPEG."""
    out, jpeg = [], None
    for m in g.sent():
        if m[0] == PHOTO_FROM:
            jpeg = bytearray() if m[1:2] == bytes([FRAME]) else None
        elif m[0] == CHUNK and jpeg is not None:
            jpeg.extend(m[1:])
        elif m[0] == END and jpeg is not None:
            out.append(bytes(jpeg))
            jpeg = None
    return out


def marks(g) -> list[bytes]:
    """The clip's beginnings and ends, VIDEO's payloads."""
    return [m[1:] for m in g.sent(VIDEO)]


def camera_on(g) -> bool:
    return g.emu._camera_awake


def record(g, seconds=2.0):
    """Opens Video and records for a while."""
    g.open_app("video")
    g.clear_sent()
    g.tap(1, settle=seconds)


# ---------------------------------------------------------------- where

def test_on_halo_only():
    assert has_module("halo", "video")
    assert not has_module("frame", "video")


def test_frame_lists_no_video(frame):
    frame.tap(2)
    frame.tap(1)                                 # Apps
    assert "Video" not in frame.screen_text()
    frame.assert_ok()


# ---------------------------------------------------------------- stopped

def test_opens_ready_to_record_with_the_camera_on(halo):
    halo.clear_sent()
    halo.open_app("video")
    assert "tap = record" in halo.screen_text()
    assert camera_on(halo)
    assert not halo.sent(VIDEO) and not frames(halo)
    halo.screenshot("video")
    halo.assert_ok()


def test_with_no_host_it_says_so_and_does_not_record(halo):
    halo.emu._bluetooth._connected = False
    halo.open_app("video")
    halo.tap(1)
    assert "no host" in halo.screen_text()
    assert not halo.sent(VIDEO) and not frames(halo)
    halo.assert_ok()


# ---------------------------------------------------------------- recording

def test_a_tap_records_frame_after_frame(halo):
    record(halo)
    assert marks(halo) == [b"\x01"]
    shots = frames(halo)
    assert len(shots) >= 3
    for jpeg in shots:
        assert Image.open(io.BytesIO(jpeg)).format == "JPEG"
    text = halo.screen_text()
    assert "REC 0:0" in text and "frames" in text and "tap = stop" in text
    halo.screenshot("video-recording")
    halo.assert_ok()


def test_frames_keep_coming_while_it_records(halo):
    record(halo, 1.0)
    first = len(frames(halo))
    halo.advance(2)
    assert len(frames(halo)) > first
    halo.assert_ok()


def test_each_frame_goes_through_noas_pipeline(halo):
    record(halo, 1.0)
    assert halo.emu.captures
    for quality, ops in halo.emu.captures:
        assert quality == "MEDIUM"
        assert ops == ("debayer_2x2", "correct_black_level",
                       "correct_white_balance", "jpeg_encode")
    halo.assert_ok()


@pytest.mark.parametrize("given, taken", [
    ("LOW", "LOW"), ("VERY_LOW", "VERY_LOW"), ("MEDIUM", "MEDIUM"),
    ("HIGH", "HIGH"), ("VERY_HIGH", "VERY_HIGH"),
    ("best", "MEDIUM"),
])
def test_the_phone_sets_the_quality(halo, given, taken):
    halo.settings({"video.quality": given})
    record(halo, 1.0)
    assert {q for q, _ in halo.emu.captures} == {taken}
    halo.assert_ok()


@pytest.mark.parametrize("res, scaled", [
    ("640", False), ("480", True), ("320", True), ("192", True), ("bad", False),
])
def test_the_phone_sets_the_resolution(halo, res, scaled):
    halo.settings({"video.resolution": res})
    record(halo, 0.5)
    assert halo.emu.captures
    want = ("debayer_2x2", "correct_black_level", "correct_white_balance",
            "resize_subsample", "jpeg_encode") if scaled else (
            "debayer_2x2", "correct_black_level", "correct_white_balance",
            "jpeg_encode")
    for _, ops in halo.emu.captures:
        assert ops == want
    halo.assert_ok()


def test_the_phone_sets_the_frame_rate(halo):
    halo.settings({"video.fps": "1"})
    record(halo, 3.0)
    # 1 fps over ~3 s: around 3 frames, far fewer than max
    assert 2 <= len(frames(halo)) <= 5
    halo.assert_ok()


def test_a_second_tap_stops_and_tells_what_was_sent(halo):
    record(halo)
    halo.tap(1)
    assert marks(halo) == [b"\x01", b"\x00"]
    n = len(frames(halo))
    # 3-digit frame counts wrap across two rows in Dogica 16
    assert f"sent {n} frames" in " ".join(halo.screen_text().split())
    halo.advance(2)
    assert len(frames(halo)) == n                # no more after the end
    assert bytes([VIDEO, 0]) == halo.sent()[-1]  # the end comes last
    halo.screenshot("video-sent")
    halo.assert_ok()


def test_recording_it_is_not_closed_for_being_left_alone(halo):
    record(halo)
    halo.advance(APP_TIMEOUT + 5)
    assert not halo.sent(APP_STOP)
    assert "tap = stop" in halo.screen_text()
    halo.assert_ok()


def test_stopped_it_is_closed_when_left_alone_and_the_camera_sleeps(halo):
    halo.open_app("video")
    halo.advance(APP_TIMEOUT + 5)
    assert halo.sent(APP_STOP)
    assert not camera_on(halo)
    halo.assert_ok()


def test_the_link_lost_ends_the_clip(halo):
    record(halo)
    halo.emu._bluetooth._connected = False
    halo.advance(1)
    n = len(frames(halo))
    halo.advance(2)
    assert len(frames(halo)) == n
    assert "no host" in halo.screen_text()
    halo.assert_ok()


def test_a_frame_the_camera_fails_is_counted_lost(halo):
    record(halo, 0.5)
    # put to sleep under it, as another app's stop() does: capture raises
    lua(halo, "frame.camera.power_save(true) return 1")
    assert "1 lost" in halo.screen_text()
    halo.screenshot("video-lost")
    assert camera_on(halo)                       # woken again
    n = len(frames(halo))
    halo.advance(1)
    assert len(frames(halo)) > n
    halo.assert_ok()


# ---------------------------------------------------------------- leaving

def test_left_recording_it_goes_on_in_the_background(halo):
    record(halo)
    halo.tap(2)                                  # back to the menu
    assert halo.sent(APP_BACKGROUND)
    assert not halo.sent(APP_STOP)
    n = len(frames(halo))
    halo.advance(5)
    # a frame a background tick, about one a second
    assert 3 <= len(frames(halo)) - n <= 7
    assert camera_on(halo)
    halo.screenshot("video-background")
    halo.assert_ok()


def test_left_stopped_it_stops_and_the_camera_sleeps(halo):
    halo.open_app("video")
    halo.tap(2)
    assert halo.sent(APP_STOP)
    assert not camera_on(halo)
    halo.assert_ok()


def test_its_memory_does_not_grow_with_the_clip(halo):
    def kb():
        return float(lua(halo, "collectgarbage('collect') "
                               "return collectgarbage('count')")[1:])

    record(halo, 2.0)
    before = kb()
    halo.advance(10)
    assert len(frames(halo)) > 20
    assert kb() < before + 2
    halo.assert_ok()


# ---------------------------------------------------------------- streamed

@pytest.fixture
def streamed(tmp_path):
    g = halo_with_stubs(tmp_path, {"video": "Video"})
    yield g
    g.stop()


def test_streamed_from_the_phone_it_records_the_same(streamed):
    phone = Phone(streamed)
    streamed.open_app("video")
    assert phone.fetches() == [(0, "video")]
    phone.serve()
    streamed.advance(0.5)
    assert "tap = record" in streamed.screen_text()
    streamed.clear_sent()
    streamed.tap(1, settle=2.0)
    assert marks(streamed) == [b"\x01"]
    assert len(frames(streamed)) >= 3
    streamed.tap(1)
    assert marks(streamed)[-1] == b"\x00"
    streamed.assert_ok()


def test_streamed_it_records_in_the_background_too(streamed):
    phone = Phone(streamed)
    streamed.open_app("video")
    phone.serve()
    streamed.advance(0.5)
    streamed.tap(1, settle=1.0)
    streamed.tap(2)
    assert streamed.sent(APP_BACKGROUND)
    n = len(frames(streamed))
    streamed.advance(3)
    assert len(frames(streamed)) > n
    # back from the background: still the app, no fetch again
    fetched = len(streamed.sent(APP_FETCH))
    streamed.open_app("video")
    assert len(streamed.sent(APP_FETCH)) == fetched
    streamed.tap(1)
    assert marks(streamed)[-1] == b"\x00"
    streamed.assert_ok()
