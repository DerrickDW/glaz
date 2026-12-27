"""Camera (apps/photo/photo.lua) and the phone remote's photo (PHOTO_TAKE,
glaz_photo), on Frame and Halo: a tap sends a JPEG to the phone,
PHOTO_FROM first, then 0x07 chunks and an 0x08 end. Frame draws the aim
cross; Halo uses glaz_cam at 640 px. Layout-exact cross tests stay on
Frame.
"""
import io
import struct

import pytest
from PIL import Image

from glasses import (APP_BACKGROUND, APP_START, APP_STOP, PHOTO_TAKE,
                     has_module)

pytestmark = pytest.mark.module("photo")

PHOTO_FROM, CHUNK, END = 0x1A, 0x07, 0x08
AIM = (261, 327)                 # the cross's default centre
WARMUP = 1.5                     # auto exposure before the first shot


def shoot(g, settle=3.0):
    """A tap in Camera, and time for the warm-up and the transfer."""
    g.clear_sent()
    g.tap(1)
    g.advance(settle)


def photos(g) -> list[bytes]:
    """The JPEGs sent, each put together from its chunks."""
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


def picture(jpeg: bytes) -> Image.Image:
    return Image.open(io.BytesIO(jpeg))


def camera_on(g) -> bool:
    return g.emu._camera_awake


def lit_at(g, x, y) -> bool:
    """A pixel at x, y as Lua draws them: from 1, the image from 0."""
    return sum(g.image().getpixel((x - 1, y - 1))) > 60


# ---------------------------------------------------------------- where

def test_on_frame_and_halo():
    assert has_module("frame", "photo")
    assert has_module("halo", "photo")


def test_halo_remotes_photo_sends_chunks(halo):
    halo.clear_sent()
    halo.send(PHOTO_TAKE, struct.pack(">HB", 512, 3))
    halo.advance(3)
    assert halo.sent(PHOTO_FROM)
    assert halo.sent(CHUNK)
    assert bytes([END]) in halo.sent()
    halo.assert_ok()


# ---------------------------------------------------------------- Camera

def test_opens_with_the_camera_on(frame):
    assert not camera_on(frame)                # off at boot
    frame.clear_sent()
    frame.open_app("photo")
    assert frame.sent(APP_START)
    text = frame.screen_text()
    assert "Camera" in text
    assert "tap = photo" in text
    assert camera_on(frame)
    frame.screenshot("camera")
    frame.assert_ok()


def test_a_cross_marks_the_photos_centre(frame):
    frame.open_app("photo")
    x, y = AIM
    assert not lit_at(frame, x, y)             # the hole in the middle
    for dx, dy in ((-20, 0), (20, 0), (0, -20), (0, 20)):
        assert lit_at(frame, x + dx, y + dy), (dx, dy)
    frame.assert_ok()


def test_the_phone_moves_the_cross(frame):
    frame.settings({"photo.aim_x": "137", "photo.aim_y": "137"})
    frame.open_app("photo")
    assert lit_at(frame, 137 - 20, 137)
    assert lit_at(frame, 137, 137 + 20)
    assert not lit_at(frame, AIM[0] - 20, AIM[1])
    frame.assert_ok()


def test_the_cross_stays_on_the_screen(frame):
    frame.settings({"photo.aim_x": "-137", "photo.aim_y": "1370"})
    frame.open_app("photo")
    # clamped by an arm, the hole and a margin: x 40, y 400 - 40
    x, y = 40, 360
    assert lit_at(frame, x - 20, y)
    assert lit_at(frame, x, y - 20)
    assert lit_at(frame, x, y + 20)
    frame.assert_ok()


def test_a_tap_sends_a_photo(frame):
    frame.open_app("photo")
    shoot(frame)
    sent = frame.sent()
    # the label first: a single shot, filed under the day
    assert sent[0] == bytes([PHOTO_FROM, 0])
    assert sent[-1] == bytes([END])
    assert all(m[0] == CHUNK for m in sent[1:-1])
    assert all(len(m) <= 246 for m in sent)      # max_length()
    [jpeg] = photos(frame)
    assert picture(jpeg).size == (512, 512)
    assert "sent 1, tap = photo" in frame.screen_text()
    frame.screenshot("camera-sent")
    frame.assert_ok()


def test_the_photo_is_what_the_camera_sees(frame):
    frame.emu.picture = Image.new("RGB", (720, 720), (200, 30, 30))
    frame.open_app("photo")
    shoot(frame)
    [jpeg] = photos(frame)
    r, g, b = picture(jpeg).convert("RGB").getpixel((256, 256))
    assert r > 150 and g < 80 and b < 80
    frame.assert_ok()


def test_every_tap_another_photo(frame):
    frame.open_app("photo")
    shoot(frame)
    shoot(frame)
    assert len(photos(frame)) == 1             # cleared between
    assert "sent 2, tap = photo" in frame.screen_text()
    frame.assert_ok()


def test_the_remotes_tap_takes_one_too(frame):
    frame.open_app("photo")
    frame.clear_sent()
    frame.remote(1, 1)
    frame.advance(3)
    assert len(photos(frame)) == 1
    assert "sent 1" in frame.screen_text()
    frame.assert_ok()


def test_an_early_tap_waits_for_the_exposure(frame):
    frame.clear_sent()
    frame.open_app("photo", settle=0)
    frame.tap(1, settle=0)
    frame.advance(WARMUP - 0.5)                # still warming up
    assert not frame.sent(PHOTO_FROM)
    frame.advance(2)
    assert len(photos(frame)) == 1
    frame.assert_ok()


def test_the_phone_sets_size_and_quality(frame):
    frame.settings({"photo.resolution": "200", "photo.quality": "VERY_LOW"})
    frame.open_app("photo")
    shoot(frame)
    [small] = photos(frame)
    assert picture(small).size == (200, 200)
    frame.settings({"photo.resolution": "200",
                      "photo.quality": "VERY_HIGH"})
    shoot(frame)
    [fine] = photos(frame)
    assert picture(fine).size == (200, 200)
    assert len(fine) > len(small)
    frame.assert_ok()


@pytest.mark.parametrize("resolution, quality", [
    ("137", "MEDIUM"),           # odd
    ("98", "MEDIUM"),            # too small
    ("722", "MEDIUM"),           # too big
    ("big", "MEDIUM"),           # not a number
    ("137.5", "MEDIUM"),         # no integer: the firmware's error
    ("512", "ULTRA"),            # no such quality
    ("512", ""),
])
def test_bad_settings_fall_back_to_the_defaults(frame, resolution,
                                                quality):
    frame.settings({"photo.resolution": resolution,
                      "photo.quality": quality})
    frame.open_app("photo")
    shoot(frame)
    [jpeg] = photos(frame)
    assert picture(jpeg).size == (512, 512)
    assert "sent 1" in frame.screen_text()
    frame.assert_ok()


def test_with_no_host_it_says_so_and_does_not_shoot(frame):
    frame.open_app("photo")
    frame.emu.connected = False
    frame.advance(0.5)                         # the next tick
    assert "no host" in frame.screen_text()
    frame.tap(1)
    frame.advance(3)
    assert not frame.sent(PHOTO_FROM) and not frame.sent(CHUNK)
    assert "no host" in frame.screen_text()
    frame.screenshot("camera-no-host")
    frame.emu.connected = True
    frame.advance(1.5)                         # the next tick
    assert "tap = photo" in frame.screen_text()
    frame.assert_ok()


def test_a_transfer_cut_short_says_send_failed(frame):
    frame.open_app("photo", settle=0)
    frame.clear_sent()
    frame.tap(1)                               # counted, in the warm-up
    frame.emu.connected = False                # the link goes
    frame.advance(5)                           # 2 s of retries a chunk
    assert "no host" in frame.screen_text()
    assert not photos(frame)
    frame.emu.connected = True
    frame.advance(0.5)
    assert "send failed, tap = photo" in frame.screen_text()
    frame.advance(10)                          # said until the next shot
    assert "send failed" in frame.screen_text()
    frame.screenshot("camera-send-failed")
    shoot(frame)                               # and it shoots again
    assert len(photos(frame)) == 1
    assert "sent 1, tap = photo" in frame.screen_text()
    frame.assert_ok()


def test_leaving_powers_the_camera_down(frame):
    frame.open_app("photo")
    shoot(frame)
    frame.clear_sent()
    frame.tap(2)
    assert frame.sent(APP_STOP)
    assert not frame.sent(APP_BACKGROUND)      # not kept running
    assert not camera_on(frame)
    frame.assert_ok()


def test_left_alone_it_closes_and_powers_down(frame):
    frame.open_app("photo")
    frame.clear_sent()
    frame.advance(58)
    assert not frame.sent(APP_STOP)            # not before APP_TIMEOUT
    assert camera_on(frame)
    frame.advance(4)                           # past 60 s
    assert frame.sent(APP_STOP)
    assert "tap = photo" not in frame.screen_text()
    assert not camera_on(frame)
    frame.assert_ok()


def test_sleep_from_camera_powers_it_down(frame):
    frame.open_app("photo")
    frame.tap(3)                               # deep sleep
    frame.advance(3)
    assert frame.emu.asleep
    assert not camera_on(frame)
    frame.assert_ok()


def test_opened_again_it_counts_from_zero(frame):
    frame.open_app("photo")
    shoot(frame)
    frame.tap(2)
    frame.open_app("photo")
    assert "tap = photo" in frame.screen_text()
    assert "sent" not in frame.screen_text()
    frame.assert_ok()


# ---------------------------------------------------------------- remote

def remote_photo(g, size=512, quality=3, settle=3.0):
    g.clear_sent()
    g.send(PHOTO_TAKE, struct.pack(">HB", size, quality))
    g.advance(settle)


def test_the_remote_takes_a_photo_from_the_menu(frame):
    frame.tap(2)
    remote_photo(frame, 200, 1)
    assert frame.sent(PHOTO_FROM) == [bytes([PHOTO_FROM, 0])]
    [jpeg] = photos(frame)
    assert picture(jpeg).size == (200, 200)
    assert not camera_on(frame)                # off again after
    assert "Menu" in frame.screen_text()          # the menu stays
    frame.assert_ok()


def test_the_remotes_quality_runs_from_very_low_to_very_high(frame):
    remote_photo(frame, 512, 1)
    [low] = photos(frame)
    remote_photo(frame, 512, 5)
    [high] = photos(frame)
    assert len(high) > len(low)
    frame.assert_ok()


@pytest.mark.parametrize("quality", [0, 137])
def test_an_unknown_quality_is_medium(frame, quality):
    remote_photo(frame, 512, 3)
    [medium] = photos(frame)
    remote_photo(frame, 512, quality)
    [jpeg] = photos(frame)
    assert jpeg == medium                        # the same picture
    frame.assert_ok()


@pytest.mark.parametrize("size", [137, 98, 722, 0, 65535])
def test_a_bad_size_is_512(frame, size):
    remote_photo(frame, size, 3)
    [jpeg] = photos(frame)
    assert picture(jpeg).size == (512, 512)
    frame.assert_ok()


def test_a_short_photo_take_is_ignored(frame):
    frame.clear_sent()
    frame.send(PHOTO_TAKE, b"\x02\x00")        # no quality
    frame.advance(3)
    assert not frame.sent(PHOTO_FROM) and not frame.sent(CHUNK)
    frame.assert_ok()


def test_the_remote_needs_a_host(frame):
    # the link goes after the request came, before the loop takes it
    frame.emu.receive(bytes([PHOTO_TAKE, 0, 3]) + struct.pack(">HB", 512, 3))
    frame.emu.connected = False
    frame.advance(3)
    assert not frame.sent(PHOTO_FROM)
    assert not camera_on(frame)
    frame.assert_ok()


def test_the_remotes_photo_leaves_camera_open_and_on(frame):
    frame.open_app("photo")
    remote_photo(frame, 200, 3)
    assert len(photos(frame)) == 1
    assert camera_on(frame)                    # Camera still needs it
    text = frame.screen_text()
    assert "Camera" in text
    shoot(frame)                               # and still shoots
    assert len(photos(frame)) == 1
    frame.assert_ok()


def test_the_remotes_photo_waits_for_the_exposure(frame):
    frame.clear_sent()
    frame.send(PHOTO_TAKE, struct.pack(">HB", 512, 3))
    frame.advance(WARMUP - 0.3)
    assert not frame.sent(PHOTO_FROM)
    frame.advance(2)
    assert len(photos(frame)) == 1
    frame.assert_ok()


# ---------------------------------------------------------------- edges

def test_a_tap_while_a_shot_is_under_way_is_not_lost(frame):
    # on_tap blocks the loop through the warm-up and the transfer; the
    # emulator sends in no time, so the warm-up is where a tap can fall
    frame.open_app("photo", settle=0)
    frame.clear_sent()
    frame.tap(1)                               # the shot, warming up
    assert not frame.sent(PHOTO_FROM)
    frame.tap(1, settle=0)                     # while it is under way
    frame.advance(3)
    assert len(photos(frame)) == 2
    assert "sent 2, tap = photo" in frame.screen_text()
    frame.assert_ok()


def test_shooting_keeps_camera_open(frame):
    frame.open_app("photo")
    frame.advance(50)
    shoot(frame)                               # 53 s after it opened
    frame.advance(50)
    assert not frame.sent(APP_STOP)
    assert "sent 1" in frame.screen_text()
    assert camera_on(frame)
    frame.advance(10)                          # 60 s after the shot
    assert frame.sent(APP_STOP)
    frame.assert_ok()


@pytest.mark.parametrize("aim_x, aim_y", [("left", "up"), ("", "")])
def test_an_aim_that_is_no_number_is_the_default(frame, aim_x, aim_y):
    frame.settings({"photo.aim_x": aim_x, "photo.aim_y": aim_y})
    frame.open_app("photo")
    x, y = AIM
    assert lit_at(frame, x - 20, y) and lit_at(frame, x, y + 20)
    frame.assert_ok()


def test_a_fractional_aim_is_rounded_down(frame):
    frame.settings({"photo.aim_x": "137.9", "photo.aim_y": "137.9"})
    frame.open_app("photo")
    assert lit_at(frame, 137 - 20, 137)
    assert lit_at(frame, 137, 137 + 20)
    frame.assert_ok()


def test_a_tilt_neither_shoots_nor_leaves(frame):
    frame.open_app("photo")
    frame.clear_sent()
    frame.tilt(1)
    frame.tilt(-1)
    frame.advance(3)
    assert not frame.sent(PHOTO_FROM) and not frame.sent(APP_STOP)
    assert "tap = photo" in frame.screen_text()
    frame.assert_ok()




def test_a_longer_photo_take_still_takes_the_photo(frame):
    frame.clear_sent()
    frame.send(PHOTO_TAKE, struct.pack(">HB", 200, 3) + b"\x89")
    frame.advance(3)
    [jpeg] = photos(frame)
    assert picture(jpeg).size == (200, 200)
    frame.assert_ok()


def test_the_remotes_photo_keeps_camera_open(frame):
    frame.open_app("photo")
    frame.advance(50)
    remote_photo(frame)                        # 53 s after it opened
    frame.advance(50)
    assert not frame.sent(APP_STOP)
    frame.assert_ok()


def start_series(frame):
    frame.open_app("timeseries")
    frame.tap(1, settle=0.8)                     # a photo every 4 s
    frame.tap(2)                                 # into the background
    frame.advance(3)


def test_the_remotes_photo_leaves_a_series_its_camera(frame):
    start_series(frame)
    remote_photo(frame, 200, 3)
    assert camera_on(frame)                      # the series still shoots
    frame.clear_sent()
    frame.advance(9)
    assert len(photos(frame)) >= 2
    frame.assert_ok()


# photo.frame + timeseries.frame + camera.min while a series is in the
# background: source debug info runs the emulator out; Frame bytecode fits
# (docs/TESTING.md, "Memory")
@pytest.mark.heap(8)
def test_leaving_camera_leaves_a_series_its_camera(frame):
    start_series(frame)
    frame.open_app("photo")
    shoot(frame)
    frame.tap(2)
    frame.clear_sent()
    frame.advance(9)
    assert camera_on(frame)
    assert len(photos(frame)) >= 2
    frame.open_app("timeseries")
    assert "failed 0" in frame.screen_text()
    frame.assert_ok()


def test_left_beside_a_stopwatch_the_camera_powers_down(frame):
    # glaz.lua keeps release_hardware() for when no module is in the
    # background; with one that does not shoot, the module powers it down
    frame.open_app("stopwatch")
    frame.tap(1)                                 # running
    frame.tap(2)                                 # to the background
    frame.open_app("photo")
    assert frame.emu._camera_awake
    frame.tap(2)
    assert not frame.emu._camera_awake
    frame.assert_ok()


# ---------------------------------------------------------------- limits

@pytest.mark.parametrize("size", [100, 720])
def test_the_smallest_and_largest_sizes_are_taken(frame, size):
    frame.settings({"photo.resolution": str(size)})
    frame.open_app("photo")
    shoot(frame)
    [jpeg] = photos(frame)
    assert picture(jpeg).size == (size, size)
    remote_photo(frame, size, 3)
    [jpeg] = photos(frame)
    assert picture(jpeg).size == (size, size)
    frame.assert_ok()


def test_the_remotes_button_twice_takes_two_photos(frame):
    frame.clear_sent()
    frame.send(PHOTO_TAKE, struct.pack(">HB", 200, 3))
    frame.advance(0.5)                         # the first warming up
    frame.send(PHOTO_TAKE, struct.pack(">HB", 200, 3))
    frame.advance(6)
    assert len(photos(frame)) == 2
    frame.assert_ok()


def test_a_double_tap_during_a_shot_leaves_after_it(frame):
    frame.open_app("photo", settle=0)
    frame.clear_sent()
    frame.tap(1, settle=0.8)                   # the shot, warming up
    frame.tap(2)                               # while it is under way
    frame.advance(3)
    assert len(photos(frame)) == 1             # it went out whole
    assert frame.sent(APP_STOP)
    assert not camera_on(frame)
    frame.assert_ok()


def test_the_hosts_break_powers_the_camera_down(frame):
    frame.open_app("photo")
    shoot(frame)
    frame.emu.break_signal()
    frame.advance(1)
    assert not frame.running()
    assert not camera_on(frame)
    frame.assert_ok()


def test_woken_after_sleep_camera_shoots_again(frame):
    frame.open_app("photo")
    shoot(frame)
    frame.tap(3, settle=3.0)                     # deep sleep from Camera
    frame.advance(2)
    frame.tap(1, settle=2.0)                     # waking is a reset
    assert frame.until("Frame app is running", since=2)
    frame.advance(1)
    # back where it was, counting from zero, the camera on again
    assert "tap = photo" in frame.screen_text()
    assert "sent" not in frame.screen_text()
    assert camera_on(frame)
    shoot(frame)
    assert len(photos(frame)) == 1
    frame.assert_ok()


def test_halo_opens_and_shoots(halo):
    halo.clear_sent()
    halo.open_app("photo")
    assert halo.sent(APP_START)
    assert "tap = photo" in halo.screen_text()
    assert camera_on(halo)
    shoot(halo)
    assert photos(halo)
    picture(photos(halo)[0])
    halo.assert_ok()


# Noa's libmpix pipeline (brilliantlabsAR/noa-app), set before every capture
NOA = ("debayer_2x2", "correct_black_level", "correct_white_balance",
       "jpeg_encode")
DENOISED = NOA[:3] + ("kernel_denoise_3x3", "jpeg_encode")


def test_halo_shoots_high_through_noas_pipeline(halo):
    halo.open_app("photo")
    shoot(halo)
    assert halo.emu.captures == [("HIGH", NOA)]
    halo.assert_ok()


def test_halo_takes_very_high(halo):
    halo.settings({"photo.quality": "HIGH"})
    halo.open_app("photo")
    shoot(halo)
    [high] = photos(halo)
    halo.settings({"photo.quality": "VERY_HIGH"})
    shoot(halo)
    [very_high] = photos(halo)
    assert halo.emu.captures[-1] == ("VERY_HIGH", NOA)
    assert len(very_high) > len(high)
    halo.assert_ok()


def test_halo_denoises_when_the_phone_says_so(halo):
    halo.settings({"photo.denoise": "on"})
    halo.open_app("photo")
    shoot(halo)
    assert halo.emu.captures[-1] == ("HIGH", DENOISED)
    halo.settings({"photo.denoise": "off"})
    shoot(halo)                                # set again for each photo
    assert halo.emu.captures[-1] == ("HIGH", NOA)
    assert len(photos(halo)) == 1
    halo.assert_ok()


def test_halo_remotes_photo_denoises_with_camera(halo):
    remote_photo(halo, 512, 5)
    assert halo.emu.captures[-1] == ("VERY_HIGH", NOA)
    halo.settings({"photo.denoise": "on"})
    remote_photo(halo, 512, 5)
    assert halo.emu.captures[-1] == ("VERY_HIGH", DENOISED)
    assert len(photos(halo)) == 1
    halo.assert_ok()


def test_halo_shoots_when_mpix_fails(halo):
    halo.emu.mpix_error = "no mpix in this firmware"
    halo.open_app("photo")
    shoot(halo)
    assert halo.emu.captures == [("HIGH", None)]   # the firmware's own
    assert len(photos(halo)) == 1
    assert "sent 1" in halo.screen_text()
    halo.assert_ok()

