"""La ventana de la asistente (fuera de pantalla) con un servicio falso."""
from PySide6.QtCore import QUrl
from PySide6.QtGui import QTextDocument
from PySide6.QtWidgets import QApplication

from kyora.ai import prompts
from kyora.ai.documents import DocumentError
from kyora.ui.ai_chat import AiChatWindow
from kyora.ui.theme import THEME

app = QApplication.instance() or QApplication([])


class FakeService:
    folder = "."

    def __init__(self, emit):
        self.emit, self.sent, self.last_answer, self.stopped = emit, [], "", False

    def send(self, text, task):
        self.sent.append((text, task))

    def stop(self):
        self.stopped = True

    def clear(self):
        self.sent = []

    def attach(self, path):
        if path.endswith(".zip"):
            raise DocumentError("no lo leo")
        return {"name": path, "chars": 200, "used": 100}

    def detach(self):
        pass


def window():
    made = AiChatWindow(THEME, FakeService)
    made.resize(800, 600)
    return made


def ask(made, text="hola"):
    made.composer.setPlainText(text)
    made.send()


def test_send_streams_an_answer():
    made = window()
    made.tasks.button(2).click()
    ask(made)
    assert made.service.sent == [("hola", prompts.FIX)] and made.send_button.text() == "Detener"
    ask(made, "otra")  # mientras responde no se envía nada más
    assert len(made.service.sent) == 1
    made.on_event({"kind": "token", "text": "**Qué** tal"})
    made.service.last_answer = "**Qué** tal"
    made.on_event({"kind": "done", "stats": {"per_second": 12.0, "truncated": False}, "saved": "C:/x/Doc.docx"})
    text = made.view.toPlainText()
    assert "hola" in text and "Qué tal" in text and "**" not in text and "Documento guardado" in text
    assert made.send_button.text() == "Enviar" and made.word_button.isEnabled()


def test_an_error_gives_the_message_back_to_retry():
    made = window()
    ask(made, "no te pierdas")
    made.on_event({"kind": "error", "message": "Ollama no está abierto", "partial": False})
    assert made.composer.toPlainText() == "no te pierdas" and "Ollama no está abierto" in made.view.toPlainText()


def test_new_chat_ignores_late_events_and_escape_stops():
    made = window()
    ask(made)
    made.new_chat()
    made.on_event({"kind": "token", "text": "tarde"})
    assert made.entries == [] and "tarde" not in made.view.toPlainText()


def test_attachment_row_and_errors():
    made = window()
    made.attach("datos.txt")
    assert not made.attachment_row.isHidden() and "50%" in made.attachment_label.text()
    made.detach()
    assert made.attachment_row.isHidden()
    made.attach("algo.zip")
    assert "no lo leo" in made.view.toPlainText()


def test_an_answer_that_starts_with_a_list_keeps_it_without_a_blank_line():
    made = window()
    ask(made, "lista")
    made.on_event({"kind": "token", "text": "- uno\n- dos"})
    made.on_event({"kind": "done", "stats": {"per_second": 1.0, "truncated": False}})
    document = made.view.document()
    blocks = [document.findBlockByNumber(i) for i in range(document.blockCount())]
    assert [b.text() for b in blocks] == ["TÚ", "lista", "KYORA", "uno", "dos"]
    assert all(b.textList() for b in blocks[-2:])


def test_the_model_cannot_load_images_or_files():
    made = window()
    assert made.view.loadResource(QTextDocument.ImageResource, QUrl("file:///C:/secreto.png")) is None
    assert not made.view.openLinks()
