"""El medidor de audio del reactor: lee el pico del altavoz y del micrófono solo mientras el escritorio se ve, reabre el
dispositivo cada cierto tiempo y no se cae si no hay micrófono (con medidores falsos: no toca Core Audio)."""
from typing import ClassVar

from kyora.system import audioMeter
from kyora.system.audioMeter import E_CAPTURE, E_RENDER, AudioMeter


class FakeMeter:
    made: ClassVar = []

    def __init__(self, flow, peaks=None, fail_open=False):
        self.flow, self.peaks, self.fail_open = flow, peaks or {E_RENDER: 0.5, E_CAPTURE: 0.2}, fail_open
        self.opened = self.closed = 0
        FakeMeter.made.append(self)

    def open(self):
        if self.fail_open:
            raise OSError("sin dispositivo")
        self.opened += 1

    def peak(self):
        value = self.peaks[self.flow]
        if isinstance(value, Exception):
            raise value
        return value

    def close(self):
        self.closed += 1


class Clock:
    def __init__(self):
        self.now = 100.0

    def __call__(self):
        return self.now


def build(active=True, make=FakeMeter):
    FakeMeter.made = []
    clock = Clock()
    state = {"active": active}
    return AudioMeter(active=lambda: state["active"], make=make, clock=clock), clock, state


def test_reads_both_peaks():
    meter, _clock, _state = build()
    assert meter.step() == audioMeter.SAMPLE_S
    assert meter.levels() == (0.5, 0.2)


def test_sleeps_and_closes_when_nobody_sees_the_desktop():
    meter, _clock, state = build()
    meter.step()
    state["active"] = False
    assert meter.step() == audioMeter.IDLE_S
    assert meter.levels() == (0.0, 0.0)
    assert all(m.closed == 1 for m in FakeMeter.made)
    state["active"] = True
    meter.step()
    assert meter.levels() == (0.5, 0.2)  # al volver se abre otra vez


def test_a_missing_microphone_reads_zero_and_is_not_retried_every_step():
    def make(flow):
        return FakeMeter(flow, fail_open=flow == E_CAPTURE)

    meter, clock, _state = build(make=make)
    meter.step()
    assert meter.levels() == (0.5, 0.0)
    mics = lambda: sum(m.flow == E_CAPTURE for m in FakeMeter.made)
    made = mics()
    clock.now += 1.0
    meter.step()
    assert mics() == made  # todavía no toca reintentar
    clock.now += audioMeter.REOPEN_S
    meter.step()
    assert mics() == made + 1


def test_a_device_that_fails_is_closed_and_reopened_later():
    peaks = {E_RENDER: OSError("quitado"), E_CAPTURE: 0.0}
    meter, clock, _state = build(make=lambda flow: FakeMeter(flow, peaks=peaks))
    meter.step()
    assert meter.levels()[0] == 0.0
    first = FakeMeter.made[0]
    assert first.closed == 1
    peaks[E_RENDER] = 0.8
    clock.now += audioMeter.REOPEN_S
    meter.step()
    assert meter.levels()[0] == 0.8


def test_the_default_device_is_asked_for_again_after_a_while():
    meter, clock, _state = build()
    meter.step()
    clock.now += audioMeter.REOPEN_S + 0.1
    meter.step()
    assert FakeMeter.made[0].closed == 1  # el anterior se soltó
    assert meter.levels() == (0.5, 0.2)
