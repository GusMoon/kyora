"""`python -m kyora.ui.avatar`: vista previa, comparación con la referencia, exportación y medición."""
import argparse
import os
import statistics
import sys
import tempfile
import time
from pathlib import Path


def arguments():
    parser = argparse.ArgumentParser(prog="python -m kyora.ui.avatar", description="Vista previa del avatar")
    parser.add_argument("--state", default="idle", choices=("idle", "listening", "thinking", "speaking"))
    parser.add_argument("--size", type=int, default=0, help="lado en píxeles")
    parser.add_argument("--still", action="store_true", help="sin animaciones")
    parser.add_argument("--ref", help="imagen de referencia (solo para comparar)")
    parser.add_argument("--export", help="guarda el dibujo quieto en un PNG")
    parser.add_argument("--compare", action="store_true", help="referencia y dibujo lado a lado, por zonas")
    parser.add_argument("--region", help="solo una zona al comparar")
    parser.add_argument("--zoom", type=float, default=1.0)
    parser.add_argument("--sheet", action="store_true", help="poses extremas en una imagen")
    parser.add_argument("--bench", action="store_true", help="mide el costo por cuadro")
    parser.add_argument("--scale", type=float, default=1.25, help="escala de pantalla al medir")
    parser.add_argument("--out", default=str(Path(tempfile.gettempdir()) / "kyora_avatar"))
    return parser.parse_args()


def bench(size, scale):
    """Pinta 10 s simulados de cada estado en una imagen del tamaño real y dice cuánto cuesta cada cuadro."""
    from PySide6.QtCore import QRectF, Qt
    from PySide6.QtGui import QImage, QPainter

    from kyora.core.avatar_motion import (
        STILL,
        AvatarMotion,
        AvatarState,
        simulated_level,
    )
    from kyora.ui.avatar.renderer import AvatarRenderer, quantize

    side = round(size * scale)
    image = QImage(side, side, QImage.Format_ARGB32_Premultiplied)
    image.setDevicePixelRatio(scale)
    renderer = AvatarRenderer()
    began = time.perf_counter()
    renderer.prepare(side, scale)
    print(f"{size} px a escala {scale}: capas en {(time.perf_counter() - began) * 1000:.0f} ms")
    for state in AvatarState:
        motion = AvatarMotion(seed=1)
        motion.set_state(state, 0.0)
        now, last, costs, cpu = 0.0, STILL, [], time.process_time()
        while now < 10.0:
            motion.set_level(simulated_level(now))
            pose = motion.frame(now)
            now += 1 / motion.fps()
            if quantize(pose) == quantize(last):
                continue
            rect = renderer.dirty_rect(last, pose, QRectF(0, 0, size, size))
            last = pose
            start = time.perf_counter()
            p = QPainter(image)
            p.setClipRect(rect)
            p.fillRect(rect, Qt.black)
            renderer.paint(p, QRectF(0, 0, size, size), pose)
            p.end()
            costs.append((time.perf_counter() - start) * 1000)
        costs.sort()
        used = (time.process_time() - cpu) / 10.0
        print(f"  {state.value:10} {len(costs) / 10:5.1f} cuadros/s  mediana {statistics.median(costs):5.1f} ms  "
              f"p95 {costs[int(len(costs) * 0.95)]:5.1f} ms  CPU {used:6.1%} de un núcleo")


def main():
    args = arguments()
    headless = args.export or args.compare or args.sheet or args.bench
    if headless:
        os.environ["QT_QPA_PLATFORM"] = "offscreen"
    from PySide6.QtWidgets import QApplication

    from kyora.ui import fonts
    from kyora.ui.theme import THEME

    app = QApplication.instance() or QApplication([])
    fonts.ensure()  # sin pantalla no hay letras del sistema: los rótulos usan las de Kyora
    app.setFont(fonts.text(THEME))
    if args.bench:
        bench(args.size or 480, args.scale)
        return 0
    if headless:
        from kyora.ui.avatar import compare

        if args.export:
            compare.render(args.size or 1024).save(args.export)
            print(args.export)
        if args.sheet:
            print(compare.sheet(args.out))
        if args.compare:
            if not args.ref:
                print("--compare necesita --ref", file=sys.stderr)
                return 2
            for path in compare.compare(args.ref, args.out, args.region, args.zoom):
                print(path)
            if not args.region:
                overlap, colour = compare.metrics(compare.load_reference(args.ref))
                print(f"silueta: {overlap:.1%} de coincidencia · color: {colour:.1f} de diferencia media (0-255)")
        return 0

    from kyora.ui.avatar.preview import Preview

    window = Preview(args.ref, animated=not args.still)
    window.stage.set_state(args.state)
    side = args.size or min(760, app.primaryScreen().availableGeometry().height() - 220)
    window.resize(side, side + 150)
    window.show()
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
