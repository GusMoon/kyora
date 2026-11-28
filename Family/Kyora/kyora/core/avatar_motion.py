"""El movimiento del avatar: respiración, parpadeo, mirada, boca y resplandor. Sin Qt ni Windows.

Recibe el instante (`now`, en segundos) y el nivel de voz (0-1) y devuelve la pose de ese momento. Las medidas van
en las coordenadas del dibujo (1024 x 1024) y los giros en grados.
"""
import math
import random
from dataclasses import dataclass
from enum import StrEnum

from kyora.core.animation import ease_out_cubic, lerp


class AvatarState(StrEnum):
    IDLE = "idle"
    LISTENING = "listening"
    THINKING = "thinking"
    SPEAKING = "speaking"


@dataclass(frozen=True)
class Mood:
    """Cómo se mueve en un estado."""

    fps: int
    breath_period: float  # s
    breath: float  # cuánto sube y baja el torso
    sway: float  # giro del pelo de atrás, en grados
    sway_period: float
    blink: tuple  # (mínimo, máximo) segundos entre parpadeos
    lid: float  # párpado en reposo (0 abierto, 1 cerrado)
    gaze: tuple  # (x, y) hacia donde mira
    brows: tuple  # (izquierda, derecha); negativo es hacia arriba
    glow_color: str
    glow: float  # opacidad del resplandor


MOODS = {
    AvatarState.IDLE: Mood(12, 4.8, 4.0, 0.8, 6.5, (2.5, 6.0), 0.0, (0.0, 0.0), (0.0, 0.0), "#7a55ff", 0.80),
    AvatarState.LISTENING: Mood(20, 3.8, 3.0, 0.5, 7.0, (3.5, 7.0), 0.0, (0.0, 0.0), (-5.0, -5.0), "#9cff3a", 1.00),
    AvatarState.THINKING: Mood(20, 5.5, 3.0, 0.6, 8.0, (1.8, 4.0), 0.12, (7.0, -6.0), (-6.0, 1.0), "#4f7bff", 0.85),
    AvatarState.SPEAKING: Mood(30, 3.6, 3.0, 0.7, 5.5, (2.5, 5.0), 0.0, (0.0, 0.0), (0.0, 0.0), "#ff5fb0", 0.72),
}

BLEND = 0.35  # s que tarda en pasar de un estado a otro
BLINK_CLOSE, BLINK_HOLD, BLINK_OPEN = 0.06, 0.03, 0.09
BLINK_TOTAL = BLINK_CLOSE + BLINK_HOLD + BLINK_OPEN
DOUBLE_BLINK = 0.15  # probabilidad de parpadear dos veces seguidas
BLINK_FPS = 30
ATTACK, RELEASE = 0.04, 0.09  # s: la boca abre deprisa y cierra algo más despacio
THINK_PULSE, THINK_DEPTH = 2.2, 0.15
MAX_STEP = 0.25  # s: tras una pausa larga no se da un salto
HEAD_LAG, HEAD_SHARE = 0.25, 0.7  # la cabeza respira un poco menos y algo después que el torso


@dataclass(frozen=True)
class Pose:
    """Todo lo que cambia en el dibujo. La pose por defecto es la de la imagen de referencia."""

    torso: float = 0.0  # desplazamiento vertical del torso
    head: float = 0.0  # desplazamiento vertical de la cabeza
    sway: float = 0.0  # giro del pelo de atrás
    lock: float = 0.0  # giro de los mechones de delante
    earring: float = 0.0  # giro de los aros
    lid: float = 0.0  # 0 abierto, 1 cerrado
    gaze_x: float = 0.0
    gaze_y: float = 0.0
    brow_l: float = 0.0
    brow_r: float = 0.0
    mouth: float = 0.0  # 0 como en la referencia, 1 abierta del todo
    glow_color: str = MOODS[AvatarState.IDLE].glow_color
    glow: float = MOODS[AvatarState.IDLE].glow


STILL = Pose()


def blink_amount(elapsed):
    """Cuánto está cerrado el ojo a los `elapsed` segundos de empezar un parpadeo."""
    if elapsed < 0 or elapsed >= BLINK_TOTAL:
        return 0.0
    if elapsed < BLINK_CLOSE:
        return elapsed / BLINK_CLOSE
    if elapsed < BLINK_CLOSE + BLINK_HOLD:
        return 1.0
    return 1.0 - (elapsed - BLINK_CLOSE - BLINK_HOLD) / BLINK_OPEN


def simulated_level(t):
    """Un nivel de voz de mentira (0-1) para ver hablar al avatar sin sonido: sílabas y pausas."""
    if math.sin(t * 1.3) + math.sin(t * 0.47) < -0.9:
        return 0.0  # pausa entre frases
    syllable = abs(math.sin(t * 9.0)) * (0.6 + 0.4 * math.sin(t * 3.1))
    return min(max(syllable, 0.0), 1.0)


def _mix_color(a, b, t):
    channels = (round(lerp(int(a[i:i + 2], 16), int(b[i:i + 2], 16), t)) for i in (1, 3, 5))
    return "#" + "".join(f"{c:02x}" for c in channels)


class AvatarMotion:
    def __init__(self, seed=None):
        self._random = random.Random(seed)
        self.state = AvatarState.IDLE
        self._from = MOODS[self.state]
        self._changed = -math.inf
        self._last = None
        self._breath_phase = self._sway_phase = 0.0
        self._level = self._mouth = 0.0
        self._blink_at = None  # cuándo toca el próximo parpadeo
        self._blink_t0 = None  # cuándo empezó el que está en curso
        self._doubled = False

    def set_state(self, state, now):
        state = AvatarState(state)
        if state == self.state:
            return
        self._from = self._mood(now)  # se parte de lo que se ve ahora: sin saltos
        self.state, self._changed = state, now
        if self._blink_at is not None:
            self._blink_at = min(self._blink_at, now + MOODS[state].blink[1])

    def set_level(self, level):
        self._level = min(max(float(level), 0.0), 1.0)

    def blinking(self):
        return self._blink_t0 is not None

    def fps(self):
        return BLINK_FPS if self.blinking() else MOODS[self.state].fps

    def _mood(self, now):
        """Las medidas de este instante: las del estado, mezcladas con las anteriores justo tras un cambio."""
        goal = MOODS[self.state]
        progress = min(max((now - self._changed) / BLEND, 0.0), 1.0)
        if progress >= 1.0:
            return goal
        k, start = ease_out_cubic(progress), self._from

        def pair(a, b):
            return lerp(a[0], b[0], k), lerp(a[1], b[1], k)

        return Mood(goal.fps, lerp(start.breath_period, goal.breath_period, k), lerp(start.breath, goal.breath, k),
                    lerp(start.sway, goal.sway, k), lerp(start.sway_period, goal.sway_period, k), goal.blink,
                    lerp(start.lid, goal.lid, k), pair(start.gaze, goal.gaze), pair(start.brows, goal.brows),
                    _mix_color(start.glow_color, goal.glow_color, k), lerp(start.glow, goal.glow, k))

    def _next_blink(self, now):
        return now + self._random.uniform(*MOODS[self.state].blink)

    def _blink(self, now):
        if self._blink_t0 is not None and now - self._blink_t0 >= BLINK_TOTAL:
            self._blink_t0 = None
            if not self._doubled and self._random.random() < DOUBLE_BLINK:
                self._doubled, self._blink_at = True, now + 0.12
            else:
                self._doubled, self._blink_at = False, self._next_blink(now)
        if self._blink_at is None:
            self._blink_at = self._next_blink(now)
        if self._blink_t0 is None and now >= self._blink_at:
            # empieza en el primer cuadro a partir de su hora, así no se salta; tras una pausa larga, se reprograma
            if now - self._blink_at > 1.0:
                self._blink_at = self._next_blink(now)
            else:
                self._blink_t0 = now
        if self._blink_t0 is None:
            return 0.0
        elapsed = now - self._blink_t0
        # el primer cuadro ya se ve algo cerrado
        return max(blink_amount(elapsed), 0.35 if elapsed == 0 else 0.0)

    def frame(self, now):
        """La pose de este instante."""
        dt = 0.0 if self._last is None else min(max(now - self._last, 0.0), MAX_STEP)
        self._last = now
        mood = self._mood(now)
        # las fases se acumulan: cambiar de periodo no da saltos
        self._breath_phase = (self._breath_phase + dt * math.tau / mood.breath_period) % math.tau
        self._sway_phase = (self._sway_phase + dt * math.tau / mood.sway_period) % math.tau

        goal = self._level if self.state == AvatarState.SPEAKING else 0.0
        tau = ATTACK if goal > self._mouth else RELEASE
        self._mouth += (goal - self._mouth) * (1.0 - math.exp(-dt / tau))
        if abs(goal - self._mouth) < 0.01:
            self._mouth = goal

        closed = self._blink(now)
        gaze_x, gaze_y = mood.gaze
        glow = mood.glow
        if self.state == AvatarState.THINKING:
            drift = math.sin(now * math.tau / 5.0)
            gaze_x, gaze_y = gaze_x + 2 * drift, gaze_y - drift
            glow += THINK_DEPTH * math.sin(now * math.tau / THINK_PULSE)
        brow_l, brow_r = mood.brows
        if self.state == AvatarState.SPEAKING:
            glow += 0.3 * self._mouth
            brow_l, brow_r = brow_l - 2 * self._mouth, brow_r - 2 * self._mouth

        return Pose(
            torso=-mood.breath * math.sin(self._breath_phase),
            head=-mood.breath * HEAD_SHARE * math.sin(self._breath_phase - HEAD_LAG),
            sway=mood.sway * math.sin(self._sway_phase),
            lock=0.4 * mood.sway * math.sin(self._sway_phase - 0.8),
            earring=1.5 * (mood.sway / 0.8) * math.sin(self._sway_phase * 2 - 1.4),
            lid=mood.lid + (1.0 - mood.lid) * closed,
            gaze_x=gaze_x, gaze_y=gaze_y, brow_l=brow_l, brow_r=brow_r,
            mouth=self._mouth, glow_color=mood.glow_color, glow=min(max(glow, 0.0), 1.0))
