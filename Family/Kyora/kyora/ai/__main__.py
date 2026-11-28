"""`python -m kyora.ai`: abre la ventana para platicar con la asistente local."""
import argparse
import logging
import sys

from kyora.ai.client import CONTEXT, MODEL, OllamaClient
from kyora.ai.service import FOLDER, AiService


def main():
    parser = argparse.ArgumentParser(prog="python -m kyora.ai", description="Asistente local de Kyora")
    parser.add_argument("--model", default=MODEL, help="modelo de Ollama")
    parser.add_argument("--ctx", type=int, default=CONTEXT, help="memoria de la plática en tokens")
    parser.add_argument("--docs", default=FOLDER, help="carpeta donde se guardan los documentos")
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(name)s %(levelname)s %(message)s")

    from PySide6.QtWidgets import QApplication

    from kyora.ui import fonts
    from kyora.ui.ai_chat import AiChatWindow
    from kyora.ui.theme import THEME

    app = QApplication.instance() or QApplication([])
    fonts.ensure()
    app.setFont(fonts.text(THEME))
    client = OllamaClient(model=args.model, context=args.ctx)
    window = AiChatWindow(THEME, lambda emit: AiService(client, emit, args.docs))
    screen = app.primaryScreen().availableGeometry()
    window.resize(min(900, screen.width() - 80), min(760, screen.height() - 80))
    window.show()
    window.check()
    window.composer.setFocus()
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
