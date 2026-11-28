"""La ventana para platicar con la asistente local: platicar, redactar, crear documentos y preguntar sobre un archivo.

Solo enseña y recoge; la conversación vive en `kyora/ai/service.py`, que avisa desde su hilo por `AiBridge`.
"""
import os
import threading

from PySide6.QtCore import QObject, Qt, QTimer, QUrl, Signal
from PySide6.QtGui import (
    QColor,
    QDesktopServices,
    QKeySequence,
    QPainter,
    QShortcut,
    QTextBlockFormat,
    QTextCharFormat,
    QTextCursor,
    QTextDocument,
    QTextDocumentFragment,
)
from PySide6.QtWidgets import (
    QButtonGroup,
    QFileDialog,
    QHBoxLayout,
    QLabel,
    QPlainTextEdit,
    QPushButton,
    QTextBrowser,
    QVBoxLayout,
    QWidget,
)

from kyora.ai import prompts
from kyora.ai.client import AiError
from kyora.ai.documents import READABLE, DocumentError
from kyora.ui import fonts, hud

REFRESH_MS = 90  # cada cuánto se repinta la respuesta mientras llega
FOLDER_LINK = "kyora-carpeta:abrir"
TASKS = (("Platicar", prompts.CHAT, "Escribe tu mensaje…"),
         ("Redactar", prompts.WRITE, "¿Qué texto necesitas? Di para quién y qué debe decir…"),
         ("Corregir", prompts.FIX, "Pega el texto que quieres corregir…"),
         ("Documento", prompts.DOCUMENT,"¿Sobre qué es el documento? Se guarda en Word al terminar…"))


class AiBridge(QObject):
    """Lleva los avisos del servicio (llegan desde otro hilo) al hilo de la interfaz."""

    event = Signal(dict)


class Transcript(QTextBrowser):
    """La conversación. No carga imágenes ni abre enlaces del modelo: lo que escribe no debe tocar archivos ni red."""

    def loadResource(self, kind, name):
        return None


class Composer(QPlainTextEdit):
    """Enter envía; Mayús+Enter salta de línea."""

    submitted = Signal()

    def keyPressEvent(self, event):
        if event.key() in (Qt.Key_Return, Qt.Key_Enter) and not event.modifiers() & Qt.ShiftModifier:
            self.submitted.emit()
        else:
            super().keyPressEvent(event)


class AiChatWindow(QWidget):
    def __init__(self, theme, make_service):
        """`make_service(emit)` devuelve el servicio de la conversación (las pruebas ponen uno falso)."""
        super().__init__()
        self.theme = theme
        self.setWindowTitle("Kyora · asistente")
        self.setAcceptDrops(True)
        self.bridge = AiBridge(self)
        self.bridge.event.connect(self.on_event, Qt.QueuedConnection)
        self.service = make_service(self.bridge.event.emit)
        self.entries = []  # ("user" | "answer" | "note" | "error", texto)
        self._streaming = False
        self._dirty = False
        self._build()
        self._refresh = QTimer(self)
        self._refresh.setInterval(REFRESH_MS)
        self._refresh.timeout.connect(self._flush)
        self._sync()

    # ---------- construcción ----------

    def _build(self):
        theme = self.theme
        layout = QVBoxLayout(self)
        layout.setContentsMargins(24, 20, 24, 20)
        layout.setSpacing(10)

        head = QHBoxLayout()
        title = QLabel(fonts.upper("Asistente"))
        title.setObjectName("title")
        self.status = QLabel("Comprobando el modelo…")
        self.status.setObjectName("dim")
        self.new_button = QPushButton("Nueva plática")
        self.new_button.clicked.connect(self.new_chat)
        head.addWidget(title)
        head.addSpacing(12)
        head.addWidget(self.status, 1)
        head.addWidget(self.new_button)
        layout.addLayout(head)

        self.view = Transcript()
        self.view.setOpenLinks(False)
        self.view.anchorClicked.connect(self._open_link)
        layout.addWidget(self.view, 1)

        self.attachment_row = QWidget()
        row = QHBoxLayout(self.attachment_row)
        row.setContentsMargins(0, 0, 0, 0)
        self.attachment_label = QLabel("")
        self.attachment_label.setObjectName("accent")
        remove = QPushButton("Quitar archivo")
        remove.clicked.connect(self.detach)
        row.addWidget(self.attachment_label, 1)
        row.addWidget(remove)
        self.attachment_row.hide()
        layout.addWidget(self.attachment_row)

        row = QHBoxLayout()
        self.tasks = QButtonGroup(self)
        for index, (text, _, _) in enumerate(TASKS):
            button = QPushButton(text)
            button.setCheckable(True)
            button.setChecked(index == 0)
            self.tasks.addButton(button, index)
            row.addWidget(button)
        self.tasks.idClicked.connect(self._task_changed)
        row.addStretch(1)
        self.attach_button = QPushButton("Adjuntar archivo")
        self.attach_button.clicked.connect(self.pick_file)
        row.addWidget(self.attach_button)
        self.word_button = QPushButton("Guardar Word")
        self.word_button.clicked.connect(lambda: self.save("docx"))
        row.addWidget(self.word_button)
        self.md_button = QPushButton("Guardar .md")
        self.md_button.clicked.connect(lambda: self.save("md"))
        row.addWidget(self.md_button)
        layout.addLayout(row)

        row = QHBoxLayout()
        self.composer = Composer()
        self.composer.setFixedHeight(84)
        self.composer.setPlaceholderText(TASKS[0][2])
        self.composer.submitted.connect(self.send)
        self.send_button = QPushButton("Enviar")
        self.send_button.setFixedSize(110, 84)
        self.send_button.clicked.connect(self._send_or_stop)
        row.addWidget(self.composer, 1)
        row.addWidget(self.send_button)
        layout.addLayout(row)

        QShortcut(QKeySequence(Qt.Key_Escape), self, activated=self.service.stop)

        css = hud.css
        self.setStyleSheet(
            hud.qss_controls(theme)
            + f"QLabel {{ color: {theme.ink}; font: {fonts.qss(theme)}; }}"
            f"QLabel#title {{ font: {fonts.qss(theme, 'label', 700)}; }}"
            f"QLabel#dim {{ color: {theme.dim}; }}"
            f"QLabel#accent {{ color: {theme.accent_text}; }}"
            f"QTextBrowser, QPlainTextEdit {{ color: {theme.ink}; background: {css(theme.field)};"
            f" border: 1px solid {css(theme.line)}; padding: 8px; font: {fonts.qss(theme)};"
            f" selection-background-color: {css(theme.gold_soft)}; }}"
            f"QPlainTextEdit:focus {{ border-color: {css(theme.gold_line)}; }}")

    def paintEvent(self, _):
        p = QPainter(self)
        p.fillRect(self.rect(), QColor(self.theme.frame))
        hud.paint_backdrop(p, self.rect(), self.theme)
        p.end()

    # ---------- estado ----------

    def check(self):
        """Comprueba en segundo plano que Ollama esté abierto y el modelo descargado."""
        def work():
            try:
                self.service.client.check()
            except AiError as error:
                self.bridge.event.emit({"kind": "status", "ok": False, "message": error.message})
            else:
                self.bridge.event.emit({"kind": "status", "ok": True,
                                        "message": f"Listo · {self.service.client.model} · todo en esta PC"})

        threading.Thread(target=work, daemon=True, name="kyora-ai-check").start()

    def task(self):
        return TASKS[self.tasks.checkedId()][1]

    def _task_changed(self, index):
        self.composer.setPlaceholderText(TASKS[index][2])
        self.composer.setFocus()

    def _sync(self):
        busy = self._streaming
        self.send_button.setText("Detener" if busy else "Enviar")
        saveable = bool(self.service.last_answer) and not busy
        self.word_button.setEnabled(saveable)
        self.md_button.setEnabled(saveable)
        self.attach_button.setEnabled(not busy)

    # ---------- acciones ----------

    def _send_or_stop(self):
        if self._streaming:
            self.service.stop()
        else:
            self.send()

    def send(self):
        text = self.composer.toPlainText().strip()
        if not text or self._streaming:
            return
        self.entries += [("user", text), ("answer", "")]
        self._streaming = True
        try:
            self.service.send(text, self.task())
        except AiError as error:
            del self.entries[-2:]
            self._streaming = False
            self.add("error", error.message)
            return
        self.composer.clear()
        self.status.setText("Pensando…")
        self._refresh.start()
        self._sync()
        self._render(follow=True)

    def new_chat(self):
        self.service.clear()
        self.entries, self._streaming, self._dirty = [], False, False
        self._refresh.stop()
        self.attachment_row.hide()
        self.status.setText("Plática nueva")
        self._sync()
        self._render()

    def pick_file(self):
        patterns = " ".join(f"*{ext}" for ext in READABLE)
        path, _ = QFileDialog.getOpenFileName(self, "Adjuntar archivo", "", f"Documentos ({patterns})")
        if path:
            self.attach(path)

    def attach(self, path):
        try:
            info = self.service.attach(path)
        except DocumentError as error:
            self.add("error", str(error))
            return
        share = info["used"] / info["chars"]
        note = f" · solo cabe el {share:.0%} (el principio)" if share < 1 else ""
        self.attachment_label.setText(f"Archivo: {info['name']}{note}")
        self.attachment_row.show()
        self.composer.setFocus()

    def detach(self):
        self.service.detach()
        self.attachment_row.hide()

    def save(self, kind):
        try:
            path = self.service.save(kind)
        except DocumentError as error:
            self.add("error", str(error))
        else:
            self.add("saved", path)

    def dragEnterEvent(self, event):
        if event.mimeData().hasUrls():
            event.acceptProposedAction()

    def dropEvent(self, event):
        paths = [u.toLocalFile() for u in event.mimeData().urls() if u.isLocalFile()]
        if paths and not self._streaming:
            self.attach(paths[0])

    def _open_link(self, url):
        if url.toString() == FOLDER_LINK:
            QDesktopServices.openUrl(QUrl.fromLocalFile(os.path.abspath(self.service.folder)))

    # ---------- avisos del servicio ----------

    def on_event(self, event):
        kind = event["kind"]
        if kind == "status":
            if not self._streaming:
                self.status.setText(event["message"])
            return
        if not self._streaming:
            return  # restos de una plática que ya se borró
        if kind == "token":
            self.entries[-1] = ("answer", self.entries[-1][1] + event["text"])
            self._dirty = True
            self.status.setText("Escribiendo…")
            return
        self._streaming = False
        self._refresh.stop()
        if kind == "done":
            stats = event["stats"]
            self.status.setText(f"Listo · {stats['per_second']:.1f} tokens por segundo")
            if stats.get("truncated"):
                self.entries.append(("note", "La respuesta llegó al límite de largo. Pide «continúa» si falta."))
            if event.get("saved"):
                self.entries.append(("saved", event["saved"]))
            if event.get("save_error"):
                self.entries.append(("error", event["save_error"]))
        elif kind == "stopped":
            self.status.setText("Detenida")
        else:
            self.status.setText("No se pudo responder")
            if not event.get("partial"):
                self.composer.setPlainText(self.entries[-2][1])  # para reintentar sin volver a escribir
            self.entries.append(("error", event["message"]))
        self.entries = [e for e in self.entries if e != ("answer", "")]
        self._sync()
        self._render()

    # ---------- pintado de la conversación ----------

    def add(self, kind, text):
        self.entries.append((kind, text))
        self._render(follow=True)

    def _flush(self):
        if self._dirty:
            self._dirty = False
            self._render()

    def _render(self, follow=False):
        bar = self.view.verticalScrollBar()
        follow = follow or bar.value() >= bar.maximum() - 4
        position = bar.value()
        document = self.view.document()
        document.clear()
        cursor = QTextCursor(document)
        for number, (kind, text) in enumerate(self.entries):
            self._insert(cursor, kind, text, first=number == 0)
        bar.setValue(bar.maximum() if follow else position)

    def _insert(self, cursor, kind, text, first):
        theme = self.theme

        def block(top):
            style = QTextBlockFormat()
            style.setTopMargin(top)
            if first and cursor.position() == 0:
                cursor.setBlockFormat(style)
            else:
                cursor.insertBlock(style, QTextCharFormat())

        def colored(color, bold=False, family=None, px=None):
            style = QTextCharFormat()
            style.setForeground(QColor(color))
            font = fonts.label(theme, bold, px) if family == "mono" else fonts.text(theme, px, bold)
            style.setFont(font)
            return style

        if kind in ("user", "answer"):
            block(16)
            name, color = ("TÚ", theme.dim) if kind == "user" else ("KYORA", theme.accent_text)
            cursor.insertText(name, colored(color, True, "mono"))
            block(4)
            if kind == "user":
                cursor.insertText(text.replace("\n", " "), colored(theme.ink))
            elif not text:
                cursor.insertText("…", colored(theme.dim))
            else:
                answer = QTextDocument()
                answer.setDefaultFont(fonts.text(theme))
                answer.setMarkdown(text, QTextDocument.MarkdownDialectGitHub | QTextDocument.MarkdownNoHTML)
                start = cursor.position()
                cursor.insertFragment(QTextDocumentFragment(answer))
                opening = cursor.document().findBlock(start)
                if not opening.text() and opening.next().isValid():  # al empezar con una lista queda un renglón vacío
                    gap = QTextCursor(opening)
                    gap.movePosition(QTextCursor.NextBlock, QTextCursor.KeepAnchor)
                    gap.removeSelectedText()
                    cursor.movePosition(QTextCursor.End)
        elif kind == "saved":
            block(10)
            cursor.insertText(f"Documento guardado: {text}  ", colored(theme.dim))
            link = colored(theme.accent_text)
            link.setAnchor(True)
            link.setAnchorHref(FOLDER_LINK)
            link.setFontUnderline(True)
            cursor.insertText("Abrir carpeta", link)
        else:
            block(10)
            cursor.insertText(text, colored(theme.warn if kind == "error" else theme.dim))
