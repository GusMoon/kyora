"""El movimiento del avatar y sus trazos: sin Qt, con el tiempo como dato."""
import subprocess
import sys
from pathlib import Path

import pytest

from kyora.core.avatar_motion import (
    BLINK_TOTAL,
    MOODS,
    AvatarMotion,
    AvatarState,
    blink_amount,
    simulated_level,
)
from kyora.core.avatar_path import bounds, morph, parse, shift


def run(motion, start, seconds, level=0.0):
    poses, now = [], start
    while now < start + seconds:
        motion.set_level(level)
        poses.append(motion.frame(now))
        now += 1 / motion.fps()
    return poses


def test_parse_reads_commands_and_rejects_bad_input():
    assert parse("M 0 0 L 4 0 8 0 Z") == (("M", (0.0, 0.0)), ("L", (4.0, 0.0)), ("L", (8.0, 0.0)), ("Z", ()))
    for bad in ("", "L 1 1", "M 1", "M 0 0 A 1 1", "M 0 0 L 1 x", "M 0 0 Z 3 3", "M 0 0 ; "):
        with pytest.raises(ValueError):
            parse(bad)


def test_morph_shift_and_bounds():
    a, b = "M 0 0 L 10 0", "M 0 10 L 20 10"
    assert parse(morph(a, b, 0.5)) == parse("M 0 5 L 15 5")
    assert parse(shift(a, 1, 2)) == parse("M 1 2 L 11 2")
    assert bounds("M 0 5 Q 8 -3 4 2") == (0.0, -3.0, 8.0, 5.0)
    with pytest.raises(ValueError):
        morph(a, "M 0 0 Q 1 1 2 2", 0.5)


def test_same_seed_gives_the_same_motion():
    assert run(AvatarMotion(seed=3), 0, 8) == run(AvatarMotion(seed=3), 0, 8)


def test_blinks_close_and_open_again():
    poses = run(AvatarMotion(seed=1), 0, 30)
    assert max(p.lid for p in poses) > 0.9
    assert sum(p.lid == 0 for p in poses) > len(poses) * 0.8
    assert blink_amount(-1) == blink_amount(BLINK_TOTAL) == 0.0


def test_a_long_pause_does_not_jump():
    motion = AvatarMotion(seed=2)
    before = run(motion, 0, 2)[-1]
    after = motion.frame(600.0)
    assert abs(after.torso - before.torso) <= 2 and after.lid == 0


def test_mouth_follows_the_level_only_while_speaking():
    motion = AvatarMotion(seed=1)
    assert run(motion, 0, 1, level=1.0)[-1].mouth == 0
    motion.set_state(AvatarState.SPEAKING, 1.0)
    opening = run(motion, 1.0, 1, level=7.0)  # el nivel se recorta a 1
    assert 0 < opening[1].mouth < 1 and opening[-1].mouth == 1
    closing = run(motion, 2.0, 1, level=0.0)
    assert closing[-1].mouth == 0


def test_changing_state_is_smooth():
    motion = AvatarMotion(seed=1)
    last = run(motion, 0, 1)[-1]
    motion.set_state(AvatarState.THINKING, 1.0)
    for pose in run(motion, 1.0, 1):
        assert abs(pose.torso - last.torso) < 1 and abs(pose.gaze_x - last.gaze_x) < 4.5
        last = pose
    assert last.gaze_y < 0 and last.glow_color == MOODS[AvatarState.THINKING].glow_color


def test_frame_rates_stay_within_budget():
    assert [MOODS[s].fps for s in AvatarState] == [12, 20, 20, 30]


def test_simulated_voice_stays_in_range_and_pauses():
    levels = [simulated_level(i / 30) for i in range(900)]
    assert all(0 <= v <= 1 for v in levels) and max(levels) > 0.6 and levels.count(0.0) > 10


def test_core_modules_do_not_need_qt():
    code = ("import sys, kyora.core.avatar_motion, kyora.core.avatar_path; "
            "sys.exit(any(m.startswith('PySide6') for m in sys.modules))")
    assert subprocess.run([sys.executable, "-c", code], cwd=Path(__file__).parent.parent, check=False).returncode == 0
