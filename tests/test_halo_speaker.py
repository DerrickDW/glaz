"""Halo-only glaz_speaker: arm PCM, play a preset, stop."""
from pathlib import Path

from glasses import LUA_EVAL, LUA_RESULT

ROOT = Path(__file__).resolve().parents[1]


def test_glaz_speaker_is_halo_only():
    assert (ROOT / "glaz" / "glaz_speaker.halo.lua").is_file()
    assert not (ROOT / "glaz" / "glaz_speaker.frame.lua").is_file()
    assert not (ROOT / "glaz" / "glaz_speaker.lua").is_file()


def test_halo_sfx_and_start_stop(halo):
    halo.clear_sent()
    halo.send(LUA_EVAL, b"\x07return require('glaz_speaker').sfx('jump')")
    halo.advance(0.5)
    assert halo.sent(LUA_RESULT)
    halo.assert_ok()
    halo.clear_sent()
    halo.send(LUA_EVAL, b"\x07require('glaz_speaker').start_pcm() "
              b"require('glaz_speaker').stop() return true")
    halo.advance(0.5)
    assert halo.sent(LUA_RESULT)
    halo.assert_ok()


def lua(halo, code: str) -> str:
    """Runs code as the phone's Lua console does; what it gave back."""
    halo.clear_sent()
    halo.send(LUA_EVAL, b"\x07" + code.encode())
    halo.advance(0.3)
    out = b"".join(m[3:] for m in halo.sent(LUA_RESULT))
    assert out[:1] == b"+", out
    return out[1:].decode()


# LE Audio and the speaker's counters as Halo's firmware has them (0.8.28;
# lua_bluetooth.c, lua_speaker.c), which the emulator does not
FIRMWARE = """
lea_calls = {}
lea_speaker = true
frame.bluetooth = frame.bluetooth or {}
frame.bluetooth.le_audio = function(a)
  if a ~= nil then
    lea_speaker = a.speaker
    lea_calls[#lea_calls + 1] = tostring(a.speaker)
  end
  return { speaker = lea_speaker, mic = true }
end
spk_stats = { pcm_bytes = 8000, pcm_bytes_failed = 640 }
frame.speaker.stats = function() return spk_stats end
"""


def test_le_audio_kept_from_the_speaker_while_it_streams(halo):
    # LE Audio takes the speaker on every Enable, even one that fails, and
    # Android retries a failing stream every 0.6 s: speech cut after half a
    # word. Halo refuses new streams while its speaker direction is off.
    lua(halo, FIRMWARE)
    lua(halo, "require('glaz_speaker').start_pcm(8000)")
    assert lua(halo, "print(table.concat(lea_calls, ','))") == "false"
    # what it played, and what it could not
    assert lua(halo, "print(require('glaz_speaker').played())") == "8000 640"
    # started again where the speaker was taken: still kept from LE Audio
    assert lua(halo, "return require('glaz_speaker').restart()") == "8000"
    assert lua(halo, "print(table.concat(lea_calls, ','))") == "false"
    lua(halo, "require('glaz_speaker').stop()")
    assert lua(halo, "print(table.concat(lea_calls, ','))") == "false,true"
    halo.assert_ok()


def test_le_audio_left_off_when_it_was(halo):
    lua(halo, FIRMWARE + "lea_speaker = false")
    lua(halo, "require('glaz_speaker').start_pcm(8000)")
    lua(halo, "require('glaz_speaker').stop()")
    assert lua(halo, "print(#lea_calls)") == "0"
    halo.assert_ok()


def test_firmware_without_le_audio_plays_all_the_same(halo):
    lua(halo, "frame.bluetooth = frame.bluetooth or {} "
              "frame.bluetooth.le_audio = nil")
    lua(halo, "require('glaz_speaker').start_pcm(8000)")
    lua(halo, "require('glaz_speaker').stop()")
    halo.assert_ok()
