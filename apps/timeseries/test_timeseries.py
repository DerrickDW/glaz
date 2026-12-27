"""Apps > Timeseries (apps/timeseries/timeseries.lua): a photo every few
seconds, sent to the phone. Frame and Halo share the module; capture is
the part's (camera.min / glaz_cam). Layout and size-exact tests stay on
Frame; Halo has a smoke open/start. A tilt picks the interval, a tap
starts and stops, and leaving a running series keeps it shooting in the
background. Each photo goes out as PHOTO_FROM [0x1A, series] and JPEG
0x07/0x08 chunks; phone settings give size, quality and start interval.
"""
import io

import pytest
from PIL import Image

from glasses import (APP_BACKGROUND, APP_START, APP_STOP, MENU_SET,
                     has_module)

pytestmark = pytest.mark.module("timeseries")

PHOTO_FROM, CHUNK, END = 0x1A, 0x07, 0x08
APP_TIMEOUT = 60     # glaz.lua: an 'app' module left alone this long closes
FIRST = 2.0         # after start(): the tap counted, 1.5 s of exposure, a tick
SCALE = "1 2 4 8 10 20 30 40 60".split()


def scale(frame):
    """The interval scale, '1 2 [4] 8 10 20 30 40 60 s'."""
    lines = [l for l in frame.screen_text().splitlines() if "[" in l]
    assert len(lines) == 1, frame.screen_text()
    return lines[0]


def chosen(frame):
    """The interval in brackets, in seconds."""
    line = scale(frame)
    return int(line[line.index("[") + 1:line.index("]")])


def photos(frame):
    """The photos sent so far, each (series, JPEG bytes)."""
    out, series, jpeg = [], None, None
    for m in frame.sent():
        if m[0] == PHOTO_FROM:
            series, jpeg = m[1], bytearray()
        elif m[0] == CHUNK and jpeg is not None:
            jpeg.extend(m[1:])
        elif m[0] == END and jpeg is not None:
            out.append((series, bytes(jpeg)))
            jpeg = None
    return out


def size(jpeg):
    return Image.open(io.BytesIO(jpeg)).size


def start(frame, settings=None):
    """Opens Timeseries and starts a series; nothing sent before it."""
    if settings:
        frame.settings(settings)
    frame.open_app("timeseries")
    frame.clear_sent()
    frame.tap(1, settle=0.8)


# ---------------------------------------------------------------- where

def test_on_frame_and_halo():
    assert has_module("frame", "timeseries")
    assert has_module("halo", "timeseries")


# ---------------------------------------------------------------- stopped

def test_opens_stopped_at_four_seconds(frame):
    frame.clear_sent()
    frame.open_app("timeseries")
    assert frame.sent(APP_START)
    text = frame.screen_text()
    assert "1 2 [4] 8 10 20 30 40 60 s" in text
    assert "stopped, tap = start" in text
    assert "sent 0  failed 0" in text
    frame.screenshot("timeseries")
    frame.advance(10)
    assert not photos(frame)                   # nothing shot while stopped
    frame.assert_ok()


def test_a_tilt_moves_along_the_scale(frame):
    frame.open_app("timeseries")
    frame.tilt(1)
    assert "1 2 4 [8] 10 20 30 40 60 s" in frame.screen_text()
    frame.tilt(-1)
    frame.tilt(-1)
    assert "1 [2] 4 8 10 20 30 40 60 s" in frame.screen_text()
    frame.assert_ok()


def test_the_scale_stops_at_its_ends(frame):
    frame.open_app("timeseries")
    for _ in range(4):
        frame.tilt(-1)
    assert chosen(frame) == 1
    for _ in range(len(SCALE) + 2):
        frame.tilt(1)
    assert chosen(frame) == 60
    assert "[60] s" in frame.screen_text()
    frame.assert_ok()


def test_the_remote_tilts_too(frame):
    frame.open_app("timeseries")
    frame.remote(2, 1)
    assert chosen(frame) == 8
    frame.remote(2, 255)
    frame.remote(2, 255)
    assert chosen(frame) == 2
    frame.assert_ok()


def test_left_stopped_it_stops(frame):
    frame.open_app("timeseries")
    frame.clear_sent()
    frame.tap(2)
    assert frame.sent(APP_STOP)
    assert not frame.sent(APP_BACKGROUND)
    frame.assert_ok()


def test_left_alone_while_stopped_it_closes(frame):
    frame.open_app("timeseries")
    frame.clear_sent()
    frame.advance(APP_TIMEOUT + 1)
    assert frame.sent(APP_STOP)
    assert "stopped" not in frame.screen_text()
    frame.assert_ok()


# ---------------------------------------------------------------- shooting

def test_a_tap_starts_after_the_exposure_settles(frame):
    start(frame)
    text = frame.screen_text()
    assert "next in 2s, tap = stop" in text      # 1.5 s of auto exposure
    assert "sent 0  failed 0" in text
    assert not photos(frame)
    frame.advance(FIRST)
    shots = photos(frame)
    assert len(shots) == 1
    series, jpeg = shots[0]
    assert 1 <= series <= 255
    assert size(jpeg) == (512, 512)              # the default size
    assert "sent 1  failed 0" in frame.screen_text()
    frame.screenshot("timeseries-running")
    frame.assert_ok()


def test_photo_from_comes_before_each_photo(frame):
    start(frame)
    frame.advance(FIRST)
    codes = [m[0] for m in frame.sent() if m[0] in (PHOTO_FROM, CHUNK, END)]
    assert codes[0] == PHOTO_FROM
    assert codes[-1] == END
    assert codes.count(PHOTO_FROM) == codes.count(END) == 1
    # each chunk fits Bluetooth's max_length()
    assert all(len(m) <= 246 for m in frame.sent(CHUNK))
    frame.assert_ok()


def test_a_photo_every_interval(frame):
    start(frame)
    frame.advance(FIRST)
    assert len(photos(frame)) == 1
    frame.advance(4)
    assert len(photos(frame)) == 2
    frame.advance(4 * 5)
    assert len(photos(frame)) == 7
    assert "sent 7  failed 0" in frame.screen_text()
    assert len({s for s, _ in photos(frame)}) == 1   # one series
    frame.assert_ok()


def test_the_countdown_runs_to_the_next_shot(frame):
    frame.open_app("timeseries")
    frame.tilt(1)
    frame.tilt(1)                              # 10 s
    frame.tap(1, settle=0.8)
    frame.advance(FIRST)                         # the first shot
    assert "next in 10s" in frame.screen_text()
    frame.advance(3)
    assert "next in 7s" in frame.screen_text()
    frame.assert_ok()


def test_a_second_tap_stops_and_the_camera_sleeps(frame):
    start(frame)
    frame.advance(FIRST)
    frame.tap(1)
    text = frame.screen_text()
    assert "stopped, tap = start" in text
    assert "sent 1  failed 0" in text            # the count stays
    assert frame.emu._camera_awake is False
    frame.clear_sent()
    frame.advance(20)
    assert not photos(frame)
    frame.assert_ok()


def test_a_new_series_starts_counting_again(frame):
    start(frame)
    frame.advance(FIRST + 4)
    first = {s for s, _ in photos(frame)}
    frame.tap(1)
    assert "sent 2  failed 0" in frame.screen_text()
    frame.advance(37)                          # the clock decides the number
    frame.clear_sent()
    frame.tap(1, settle=0.8)
    assert "sent 0  failed 0" in frame.screen_text()
    frame.advance(FIRST)
    second = {s for s, _ in photos(frame)}
    assert len(first) == len(second) == 1
    assert first != second                       # another folder on the phone
    frame.assert_ok()


def test_a_shorter_interval_does_not_wait_out_the_longer(frame):
    frame.open_app("timeseries")
    for _ in range(4):
        frame.tilt(1)                          # 30 s
    frame.tap(1, settle=0.8)
    frame.advance(FIRST)
    assert len(photos(frame)) == 1
    assert "next in 30s" in frame.screen_text()
    for _ in range(4):
        frame.tilt(-1)                         # 4 s
    assert chosen(frame) == 4
    text = frame.screen_text()
    assert "next in 4s" in text or "next in 3s" in text
    frame.advance(4.5)
    assert len(photos(frame)) == 2
    frame.assert_ok()


def test_a_longer_interval_counts_from_the_next_shot(frame):
    start(frame)
    frame.advance(FIRST)                       # a shot, the next in 4 s
    frame.tilt(1)                              # 8 s
    frame.advance(2.0)
    assert len(photos(frame)) == 1
    frame.advance(1.0)                         # the shot already due
    assert len(photos(frame)) == 2
    frame.advance(7.0)
    assert len(photos(frame)) == 2
    frame.advance(1.0)                         # 8 s after it
    assert len(photos(frame)) == 3
    frame.assert_ok()


def test_at_one_second_it_keeps_up(frame):
    frame.open_app("timeseries")
    frame.tilt(-1)
    frame.tilt(-1)
    frame.clear_sent()
    frame.tap(1, settle=0.8)
    frame.advance(FIRST + 10)
    # one a second, give or take a tick; never a burst of the backlog
    assert 10 <= len(photos(frame)) <= 12
    frame.assert_ok()


def test_a_running_series_is_not_closed_by_the_timeout(frame):
    start(frame)
    frame.clear_sent()
    frame.advance(APP_TIMEOUT + 2)
    assert frame.sent(APP_BACKGROUND)          # off screen, not stopped
    assert not frame.sent(APP_STOP)
    before = len(photos(frame))
    frame.advance(8)
    assert len(photos(frame)) >= before + 2
    frame.assert_ok()


# ---------------------------------------------------------------- background

def test_left_running_it_shoots_in_the_background(frame):
    start(frame)
    frame.advance(FIRST)
    frame.clear_sent()
    frame.tap(2)
    assert frame.sent(APP_BACKGROUND)
    assert not frame.sent(APP_STOP)
    frame.advance(40)
    assert 9 <= len(photos(frame)) <= 11       # every 4 s, on whole seconds
    frame.open_app("timeseries")
    text = frame.screen_text()
    assert "tap = stop" in text
    sent = int(text.split("sent ")[1].split()[0])
    assert sent >= 10
    frame.assert_ok()


def test_stopped_from_the_background_view_it_quits(frame):
    start(frame)
    frame.tap(2)
    frame.open_app("timeseries")
    frame.tap(1)                               # stop
    frame.clear_sent()
    frame.tap(2)
    assert frame.sent(APP_STOP)
    frame.advance(20)
    assert not photos(frame)
    frame.assert_ok()


def test_closed_it_opens_again_from_the_start(frame):
    start(frame)
    frame.tilt(1)                              # 8 s
    frame.advance(FIRST)
    frame.tap(1)                               # stop
    assert "sent 1" in frame.screen_text()
    frame.tap(2)                               # and closed: dropped
    frame.open_app("timeseries")
    assert chosen(frame) == 4
    assert "sent 0  failed 0" in frame.screen_text()
    frame.assert_ok()


# ---------------------------------------------------------------- no host

def test_without_a_host_it_waits(frame):
    frame.open_app("timeseries")
    frame.emu.connected = False
    frame.tap(1, settle=0.8)
    frame.advance(10)
    assert "no host, waiting" in frame.screen_text()
    assert not photos(frame)
    frame.clear_sent()
    frame.emu.connected = True
    frame.advance(1)
    assert len(photos(frame)) == 1
    assert "sent 1  failed 0" in frame.screen_text()
    # the missed shots are dropped, not made up for: the rhythm starts
    # again from this one
    frame.advance(3)
    assert len(photos(frame)) == 1
    frame.advance(1.5)
    assert len(photos(frame)) == 2
    frame.assert_ok()


# ---------------------------------------------------------------- failures

def test_a_failed_shot_is_counted_and_the_camera_woken(frame):
    start(frame)
    frame.advance(FIRST)
    # the Camera module powers the camera down on exit
    frame.emu._camera_awake = False
    frame.advance(4)
    assert "sent 1  failed 1" in frame.screen_text()
    assert frame.emu._camera_awake is True
    frame.advance(4)
    assert "sent 2  failed 1" in frame.screen_text()
    assert len(photos(frame)) == 2
    frame.assert_ok()


# ---------------------------------------------------------------- settings

def test_the_phone_sets_where_a_series_starts(frame):
    start(frame, {"timeseries.interval": "10"})
    assert chosen(frame) == 10
    frame.advance(FIRST + 10)
    assert len(photos(frame)) == 2
    frame.tilt(1)                              # tilt still changes it
    assert chosen(frame) == 20
    frame.assert_ok()


def test_an_interval_off_the_scale_is_ignored(frame):
    start(frame, {"timeseries.interval": "137"})
    assert chosen(frame) == 4
    frame.assert_ok()


def test_a_new_size_applies_from_the_next_shot(frame):
    start(frame)
    frame.advance(FIRST)
    frame.settings({"timeseries.resolution": "200"})
    frame.advance(4)
    first, second = photos(frame)
    assert size(first[1]) == (512, 512)
    assert size(second[1]) == (200, 200)
    assert first[0] == second[0]                 # the same series
    frame.assert_ok()


def test_the_phone_sets_the_size(frame):
    start(frame, {"timeseries.resolution": "300"})
    frame.advance(FIRST)
    assert size(photos(frame)[0][1]) == (300, 300)
    frame.assert_ok()


@pytest.mark.parametrize("bad", ["137", "98", "722", "300.5", "big"])
def test_a_size_the_camera_cannot_take_falls_back(frame, bad):
    start(frame, {"timeseries.resolution": bad})
    frame.advance(FIRST)
    shots = photos(frame)
    assert len(shots) == 1
    assert size(shots[0][1]) == (512, 512)
    assert "failed 0" in frame.screen_text()
    frame.assert_ok()


def jpeg_at(frame, settings):
    start(frame, settings)
    frame.advance(FIRST)
    frame.tap(1)                                 # stop
    return photos(frame)[0][1]


def test_the_phone_sets_the_quality(frame):
    medium = jpeg_at(frame, {"timeseries.quality": "MEDIUM"})
    high = jpeg_at(frame, {"timeseries.quality": "HIGH"})
    very_low = jpeg_at(frame, {"timeseries.quality": "VERY_LOW"})
    assert len(very_low) < len(medium) < len(high)
    # unset, it is MEDIUM
    assert jpeg_at(frame, {"photo.quality": "HIGH"}) == medium
    frame.assert_ok()


def test_an_unknown_quality_is_medium(frame):
    medium = jpeg_at(frame, {"timeseries.quality": "MEDIUM"})
    assert jpeg_at(frame, {"timeseries.quality": "ULTRA"}) == medium
    frame.assert_ok()


def test_every_quality_of_the_camera_is_taken(frame):
    names = ["VERY_LOW", "LOW", "MEDIUM", "HIGH", "VERY_HIGH"]
    sizes = [len(jpeg_at(frame, {"timeseries.quality": q})) for q in names]
    assert sizes == sorted(sizes)
    assert len(set(sizes)) == len(sizes)         # none fell back to MEDIUM
    frame.assert_ok()


@pytest.mark.parametrize("res", [100, 720])
def test_the_ends_of_the_size_range_are_taken(frame, res):
    start(frame, {"timeseries.resolution": str(res)})
    frame.advance(FIRST)
    assert size(photos(frame)[0][1]) == (res, res)
    frame.assert_ok()


@pytest.mark.parametrize("value", ["1", "60"])
def test_the_phone_interval_at_the_ends_of_the_scale(frame, value):
    start(frame, {"timeseries.interval": value})
    assert chosen(frame) == int(value)
    frame.assert_ok()


def test_the_phone_interval_wins_over_a_tilt_before_the_start(frame):
    # the phone sends every setting, the default interval too; a series
    # starts at it, whatever was tilted to before
    frame.settings({"timeseries.interval": "4"})
    frame.open_app("timeseries")
    frame.tilt(1)                              # 8 s
    frame.tap(1, settle=0.8)
    assert chosen(frame) == 4
    frame.assert_ok()


def test_without_a_phone_interval_a_tilt_before_the_start_holds(frame):
    frame.open_app("timeseries")
    frame.tilt(1)                              # 8 s
    frame.tap(1, settle=0.8)
    assert chosen(frame) == 8
    frame.assert_ok()


# ---------------------------------------------------------------- more

def test_the_screen_reads_scale_status_counts(frame):
    frame.open_app("timeseries")
    lines = frame.screen_text().splitlines()
    assert "Time series" in lines[0]             # the breadcrumb
    body = lines[lines.index("1 2 [4] 8 10 20 30 40 60 s"):]
    assert body == ["1 2 [4] 8 10 20 30 40 60 s", "stopped, tap = start",
                    "sent 0  failed 0"]
    frame.assert_ok()


def test_the_remote_taps_too(frame):
    frame.open_app("timeseries")
    frame.clear_sent()
    frame.remote(1, 1, settle=0.8)
    assert "tap = stop" in frame.screen_text()
    frame.advance(FIRST)
    assert len(photos(frame)) == 1
    frame.remote(1, 1)
    assert "stopped, tap = start" in frame.screen_text()
    frame.advance(10)
    assert len(photos(frame)) == 1
    frame.assert_ok()


def test_the_series_number_comes_from_the_clock(frame):
    frame.open_app("timeseries")
    frame.clear_sent()
    before = frame.emu.utc()
    frame.tap(1, settle=0.8)
    after = frame.emu.utc()
    frame.advance(FIRST)
    series = photos(frame)[0][0]
    # utc() at the tap, modulo 255, plus one: 1..255
    assert series - 1 in {s % 255 for s in range(int(before), int(after) + 1)}
    frame.assert_ok()


def test_stopped_while_warming_up_nothing_is_shot(frame):
    start(frame)
    frame.tap(1)                               # before the 1.5 s are up
    assert "stopped, tap = start" in frame.screen_text()
    frame.advance(20)
    assert not frame.sent(PHOTO_FROM)
    assert not photos(frame)
    assert "sent 0  failed 0" in frame.screen_text()
    frame.assert_ok()


def test_a_start_wakes_the_camera(frame):
    start(frame)
    frame.tap(1)                                 # stopped: the camera sleeps
    assert frame.emu._camera_awake is False
    frame.tap(1, settle=0.8)
    assert frame.emu._camera_awake is True
    frame.advance(FIRST)
    assert "sent 1  failed 0" in frame.screen_text()
    frame.assert_ok()


# ---------------------------------------------------------------- leaving

def background_icon(frame):
    """Pixels of the top bar's play triangle: GREEN, palette 10."""
    return sum(1 for v in frame.emu.display.front[:640 * 40] if v == 10)


def test_the_background_icon_shows_while_it_runs(frame):
    start(frame)
    frame.advance(FIRST)
    frame.tap(2)                                 # into the background
    assert background_icon(frame) > 0
    frame.screenshot("timeseries-background")
    frame.open_app("timeseries")
    frame.tap(1)                                 # stop
    frame.tap(2)                                 # closed: the menu
    assert "Apps" in frame.screen_text()
    assert background_icon(frame) == 0
    frame.assert_ok()


def test_in_the_background_without_a_host_it_waits_awake(frame):
    start(frame)
    frame.advance(FIRST)
    frame.tap(2)                                 # into the background
    frame.emu.connected = False
    frame.clear_sent()
    frame.advance(120)                           # past SLEEP_AFTER, LINK_GRACE
    assert not frame.emu.asleep                  # a series keeps it up
    assert not photos(frame)
    frame.emu.connected = True
    frame.advance(2)
    assert len(photos(frame)) == 1
    frame.advance(4)
    assert len(photos(frame)) == 2
    frame.assert_ok()


def test_a_new_menu_from_the_phone_stops_the_series(frame):
    start(frame)
    frame.advance(FIRST)
    frame.tap(2)                               # into the background
    frame.clear_sent()
    frame.send(MENU_SET, "Coffee\nTea")
    assert frame.sent(APP_STOP)
    frame.advance(20)
    assert not photos(frame)
    assert frame.emu._camera_awake is False
    frame.assert_ok()


def test_the_hosts_break_stops_the_series(frame):
    start(frame)
    frame.advance(FIRST)
    frame.tap(2)                                 # into the background
    frame.clear_sent()
    frame.emu.break_signal()
    frame.advance(10)
    assert not frame.running()
    assert not photos(frame)
    assert not any("restarting" in l for l in frame.lines)


def test_the_hosts_break_puts_the_camera_to_sleep(frame):
    start(frame)
    frame.advance(FIRST)
    frame.tap(2)                                 # into the background
    frame.emu.break_signal()
    frame.advance(1)
    assert frame.emu._camera_awake is False      # stop() ran


# ---------------------------------------------------------------- edges

def series_of_start(frame, at=None):
    """Starts a series, at utc() at when given, waits for its first photo
    and stops it: its number."""
    if at is not None:
        frame.advance(at - frame.emu.utc())
    frame.clear_sent()
    frame.tap(1, settle=0.8)
    frame.advance(FIRST)
    frame.tap(1)                                 # stop
    return photos(frame)[0][0]


def test_a_start_255_s_later_is_still_a_new_series(frame):
    # the number comes from the clock, which gives it again 255 s on;
    # the phone would put both series in one folder
    frame.open_app("timeseries")
    at = frame.emu.utc()
    first = series_of_start(frame)
    while frame.emu.utc() < at + 250:            # kept open by tilts
        frame.tilt(1)
        frame.tilt(-1)
        frame.advance(min(40, at + 250 - frame.emu.utc()))
    second = series_of_start(frame, at + 255)    # the same moment, 255 s on
    assert 1 <= second <= 255
    assert second != first
    frame.assert_ok()


def test_a_start_255_s_after_closing_is_still_a_new_series(frame):
    frame.open_app("timeseries")
    at = frame.emu.utc()
    first = series_of_start(frame)
    frame.tap(2)                                 # closed: the module dropped
    frame.advance(at + 250 - frame.emu.utc())
    frame.open_app("timeseries")
    assert series_of_start(frame, at + 255) != first
    frame.assert_ok()


def test_a_tilt_past_the_end_while_shooting_keeps_the_rhythm(frame):
    start(frame, {"timeseries.interval": "60"})
    frame.advance(FIRST)
    assert len(photos(frame)) == 1
    frame.tilt(1)                              # nothing past 60
    frame.tilt(1)
    assert chosen(frame) == 60
    frame.advance(55)
    assert len(photos(frame)) == 1
    frame.advance(6)
    assert len(photos(frame)) == 2
    frame.assert_ok()


def test_rapid_start_stop_start_shoots_one_series(frame):
    frame.open_app("timeseries")
    frame.clear_sent()
    for _ in range(3):                           # start, stop, start
        frame.tap(1, settle=0.8)
    assert "tap = stop" in frame.screen_text()
    frame.advance(FIRST + 4)
    shots = photos(frame)
    assert len(shots) == 2
    assert len({s for s, _ in shots}) == 1
    assert "sent 2  failed 0" in frame.screen_text()
    frame.assert_ok()


def test_the_link_lost_mid_series_keeps_the_counts(frame):
    start(frame)
    frame.advance(FIRST + 4)                     # two shots
    frame.emu.connected = False
    frame.advance(10)
    assert "no host, waiting" in frame.screen_text()
    assert "sent 2  failed 0" in frame.screen_text()
    frame.emu.connected = True
    frame.advance(1)
    assert "sent 3  failed 0" in frame.screen_text()
    assert len({s for s, _ in photos(frame)}) == 1   # still one series
    frame.assert_ok()


def test_asleep_while_shooting_the_series_stops(frame):
    start(frame)
    frame.advance(FIRST)
    frame.tap(3)                                 # three taps: to sleep
    frame.advance(2)
    assert frame.emu.asleep
    assert frame.emu._camera_awake is False
    frame.clear_sent()
    frame.advance(20)
    assert not photos(frame)
    frame.assert_ok()


def test_halo_opens_and_can_start(halo):
    halo.clear_sent()
    halo.open_app("timeseries")
    assert halo.sent(APP_START)
    assert "Time series" in halo.screen_text() or "stopped" in halo.screen_text()
    halo.tap(1)
    halo.advance(2)
    assert "tap = stop" in halo.screen_text() or "next in" in halo.screen_text()
    halo.assert_ok()


def test_halo_series_stays_medium_and_never_denoises(halo):
    # Camera's denoise is its own; a series sends a photo every few seconds
    start(halo, {"photo.denoise": "on", "photo.quality": "VERY_HIGH"})
    halo.advance(10)
    assert len(photos(halo)) >= 2
    assert set(halo.emu.captures) == {
        ("MEDIUM", ("debayer_2x2", "correct_black_level",
                    "correct_white_balance", "jpeg_encode"))}
    halo.assert_ok()

