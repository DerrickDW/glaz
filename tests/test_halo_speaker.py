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
