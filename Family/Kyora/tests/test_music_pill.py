"""La tarjeta de lo que suena: ondas, carátula y botones (Qt fuera de pantalla)."""
import struct
import time
from itertools import pairwise

from PySide6.QtCore import QByteArray, QRectF
from PySide6.QtGui import QImage
from PySide6.QtMultimedia import QAudioBuffer, QAudioFormat
from PySide6.QtWidgets import QApplication

from kyora.ui import musicpill
from kyora.ui.musicpage import level_of
from kyora.ui.theme import THEME

app = QApplication.instance() or QApplication([])


def buffer(samples, kind, code):
    fmt = QAudioFormat()
    fmt.setSampleRate(44100)
    fmt.setChannelCount(1)
    fmt.setSampleFormat(kind)
    return QAudioBuffer(QByteArray(struct.pack(f"<{len(samples)}{code}", *samples)), fmt)


def pump(ms):
    end = time.monotonic() + ms / 1000
    while time.monotonic() < end:
        app.processEvents()


# ---------- el nivel del audio ----------

def test_level_of_measures_how_loud_a_chunk_is():
    fmt = QAudioFormat.SampleFormat
    assert level_of(buffer([0] * 64, fmt.Int16, "h")) == 0.0
    half = level_of(buffer([16384, -16384] * 32, fmt.Int16, "h"))
    assert abs(half - 0.5) < 0.01
    assert abs(level_of(buffer([0.25, -0.25] * 32, fmt.Float, "f")) - 0.25) < 0.01
    assert level_of(buffer([32767] * 64, fmt.Int16, "h")) <= 1.0


# ---------- las ondas ----------

def test_wave_averages_each_part_of_the_song_and_marks_where_it_is():
    wave = musicpill.Wave()
    assert wave.index() == 0 and wave.level(0) is None
    wave.moved(0, 100_000)                       # sin datos de duración aún no se guarda nada, con ella sí
    wave.add(0.2)
    wave.add(0.4)
    assert abs(wave.level(0) - 0.3) < 1e-9
    wave.moved(50_000, 100_000)
    assert wave.index() == musicpill.BARS // 2
    wave.add(0.1)
    assert wave.level(wave.index()) == 0.1
    assert abs(wave.reference() - 0.3) < 1e-9
    wave.reset()
    assert wave.level(0) is None and wave.dur == 0


def test_wave_ignores_levels_until_the_duration_is_known():
    wave = musicpill.Wave()
    wave.add(0.5)
    assert all(c == 0 for c in wave.count)


def test_clock_text():
    assert musicpill.clock(3_200) == "00:03" and musicpill.clock(25_900) == "00:25"
    assert musicpill.clock(605_000) == "10:05" and musicpill.clock(-5) == "00:00"


# ---------- la cápsula en el panel ----------

def test_even_the_smallest_card_keeps_everything_inside_the_screen():
    box = QRectF(0, 0, 380, musicpill.MIN_H)
    pill = musicpill.MusicPill(THEME)
    pill.set_state("x", True, "id", has_next=True)
    rects = pill.layout(box)
    assert all(rects["screen"].contains(rects[n]) for n in ("title", "time", "wave"))
    assert rects["title"].right() <= rects["time"].left() and rects["screen"].bottom() <= musicpill.MIN_H


def test_the_title_slides_only_when_it_does_not_fit_and_plays():
    pill = musicpill.MusicPill(THEME)
    assert pill.set_state("Corta", True) is True and not pill.scrolling()
    assert pill.set_state("Corta", True) is False
    pill.set_state("Un nombre larguísimo de canción que no cabe en la cápsula ni de broma", True)
    assert pill.scrolling()
    pill.step()
    assert pill.offset == musicpill.STEP_PX
    pill.set_state(pill.title, False)
    assert not pill.scrolling()
    pill.set_state("Otra", True)
    assert pill.offset == 0 and pill.wave.dur == 0             # canción nueva: empieza de cero


# ---------- carátula, anterior y siguiente ----------

class FakeReply:
    def __init__(self, data, ok=True):
        self._data, self._ok = data, ok
        self.deleted = False

    def error(self):
        from PySide6.QtNetwork import QNetworkReply
        return QNetworkReply.NetworkError.NoError if self._ok else QNetworkReply.NetworkError.HostNotFoundError

    def readAll(self):
        return self._data

    def deleteLater(self):
        self.deleted = True


def jpeg_bytes(width, height):
    from PySide6.QtCore import QBuffer, QIODevice
    from PySide6.QtGui import QColor

    image = QImage(width, height, QImage.Format_RGB32)
    image.fill(QColor("#336699"))
    buf = QBuffer()
    buf.open(QIODevice.WriteOnly)
    image.save(buf, "PNG")
    return buf.data()


def test_covers_keep_their_shape_cached_and_announced():
    covers = musicpill.Covers()
    seen = []
    covers.ready.connect(lambda vid, image: seen.append((vid, image.width(), image.height())))
    covers._asked.add("abc")
    covers._done(FakeReply(jpeg_bytes(320, 180)), "abc")
    assert seen == [("abc", 320, 180)]                                                         # tal cual: ni recorte ni estirón
    assert covers.get("abc").width() == 320 and "abc" not in covers._asked                     # ya está: no vuelve a pedirla
    covers._done(FakeReply(jpeg_bytes(1000, 500)), "big")                                      # una enorme se reduce, sin deformarse
    assert seen[-1] == ("big", musicpill.COVER_PX, musicpill.COVER_PX // 2)
    seen.pop()
    covers._done(FakeReply(b"", ok=False), "zzz")                                              # sin red: nada, sin fallar
    assert len(seen) == 1 and covers.get("") is None


def test_covers_cache_keeps_only_the_latest():
    covers = musicpill.Covers()
    for n in range(musicpill.COVER_CACHE + 3):
        covers._done(FakeReply(jpeg_bytes(40, 40)), f"v{n}")
    assert len(covers._cache) == musicpill.COVER_CACHE and "v0" not in covers._cache and "v14" in covers._cache


def test_every_button_is_on_the_screen_keys_in_the_middle_and_arrows_at_the_sides():
    pill = musicpill.MusicPill(THEME)
    pill.set_state("x", True, "id", has_next=True)
    for height in (musicpill.PILL_H, musicpill.MIN_H):
        box = QRectF(0, 0, 380, height)
        assert [n for n, _ in pill.hits(box)] == ["music_toggle", "music_download", "music_stop", "music_prev", "music_next"]
        rects = dict(pill.hits(box))
        layout = pill.layout(box)
        screen = layout["screen"]
        assert all(screen.contains(r) for r in rects.values())                           # todo cae dentro de la carátula
        keys = [rects[n] for n in ("music_toggle", "music_download", "music_stop")]
        assert all(a.right() < b.left() for a, b in pairwise(keys))                      # en fila, de izquierda a derecha
        assert len({round(r.center().y(), 1) for r in keys}) == 1 and len({round(r.width(), 1) for r in keys}) == 1
        prev, nxt = rects["music_prev"], rects["music_next"]                             # las flechas, a cada lado de las teclas
        assert prev.right() < keys[0].left() and keys[-1].right() < nxt.left()
        assert abs(prev.center().y() - keys[0].center().y()) < 1
        for button in [*keys, prev, nxt]:                                                # y sin pisar el nombre, el tiempo ni las ondas
            assert not any(button.intersects(layout[n]) for n in ("title", "time", "wave")), height
    pill.set_state("x", True, "id", has_next=False)
    assert "music_next" not in [n for n, _ in pill.hits(box)]


def test_screen_holds_waves_time_and_title_with_no_frame_of_its_own():
    pill = musicpill.MusicPill(THEME)
    pill.set_state("Una canción", True, "id")
    rects = pill.layout(QRectF(0, 0, 380, musicpill.PILL_H))
    for name in ("wave", "time", "title"):
        assert rects["screen"].contains(rects[name]), name
    assert rects["title"].top() == rects["time"].top() and rects["title"].right() <= rects["time"].left()   # una sola fila
    assert rects["time"].bottom() < rects["wave"].top() and rects["title"].width() == musicpill.title_width()
    assert rects["screen"].left() == musicpill.SIDE                                      # pegada al borde del cuerpo: sin marco negro


def paint_pill(pill, over, hover=None):
    from PySide6.QtGui import QColor, QPainter, QPixmap

    image = QPixmap(380, musicpill.PILL_H)
    image.fill(QColor("#000000"))
    p = QPainter(image)
    pill.paint(p, QRectF(0, 0, 380, musicpill.PILL_H), hover, over)
    p.end()
    return image.toImage()


def test_the_arrows_only_show_while_the_cursor_is_over_the_screen():
    pill = musicpill.MusicPill(THEME)
    pill.set_state("x", True, "id", has_next=True)
    layout = pill.layout(QRectF(0, 0, 380, musicpill.PILL_H))
    left, right = layout["prev"].center().toPoint(), layout["next"].center().toPoint()
    hidden, shown = paint_pill(pill, over=False), paint_pill(pill, over=True)
    assert hidden.pixelColor(left) != shown.pixelColor(left) and hidden.pixelColor(right) != shown.pixelColor(right)
    assert paint_pill(pill, over=False, hover="music_next") != hidden                   # bajo una flecha siempre se ve
    pill.set_state("x", True, "id", has_next=False)
    assert paint_pill(pill, over=True).pixelColor(right) == hidden.pixelColor(right)    # sin siguiente, no hay flecha


def test_the_download_key_shows_how_the_download_goes():
    pill = musicpill.MusicPill(THEME)
    pill.set_state("x", True, "id", has_next=True)
    key = pill.layout(QRectF(0, 0, 380, musicpill.PILL_H))["download"].center().toPoint()
    seen = {}
    for state in ("", "doing", "done", "error"):
        pill.set_state("x", True, "id", has_next=True, download=state)
        seen[state] = paint_pill(pill, over=True).copy(key.x() - 16, key.y() - 16, 32, 32)
    assert len({image for image in map(lambda i: i.constBits().tobytes(), seen.values())}) == 4     # los cuatro se ven distintos


def test_the_screen_is_painted_once_and_reused_until_something_changes():
    from PySide6.QtGui import QPixmap

    pill = musicpill.MusicPill(THEME)
    pill.set_state("x", True, "id", has_next=True)
    paint_pill(pill, over=False)
    first = pill._baked[1]
    paint_pill(pill, over=True)
    assert pill._baked[1] is first                                                       # solo cambió lo de encima
    pill.cover = QPixmap(40, 40)
    paint_pill(pill, over=False)
    assert pill._baked[1] is not first                                                   # llegó la carátula: se rehace


def make_page(count=3, at=1):
    from kyora.ui.musicpage import MusicPage

    page = MusicPage(THEME, lambda *a, **k: None)
    page.queue = [{"id": f"s{n}", "title": f"t{n}"} for n in range(count)]
    page.at, page.sound = at, "playing"
    started = []
    page._start = lambda: started.append(page.at)
    return page, started


class FakePlayer:
    def __init__(self, position):
        self.sought = []
        self.player = type("P", (), {"position": staticmethod(lambda: position)})()

    def seek(self, ms):
        self.sought.append(ms)


def test_next_and_previous_move_through_the_queue():
    page, started = make_page()
    page.next_track()
    assert page.at == 2 and started == [2]
    page.next_track()                                       # era la última: no pasa nada
    assert page.at == 2 and started == [2]
    page.previous_track()
    assert page.at == 1 and started == [2, 1]
    page.sound = ""
    page.next_track()
    page.previous_track()
    assert started == [2, 1]                                # sin nada sonando, tampoco


def test_previous_restarts_the_song_after_a_few_seconds_or_on_the_first_one():
    page, started = make_page(at=2)
    page.player = FakePlayer(position=9000)
    page.previous_track()
    assert page.player.sought == [0] and page.at == 2 and not started
    page.player = FakePlayer(position=500)
    page.previous_track()
    assert page.at == 1 and started == [1]
    page.at = 0
    page.player = FakePlayer(position=500)
    page.previous_track()
    assert page.player.sought == [0] and page.at == 0


def test_announce_carries_the_id_and_whether_there_is_a_next_song():
    page, _ = make_page(at=2)
    seen = []
    page.playing_changed.connect(seen.append)
    page._announce()
    assert seen[-1] == {"title": "t2", "playing": True, "id": "s2", "next": False, "download": ""}
    page.at = 0
    page._announce()
    assert seen[-1]["next"] is True
