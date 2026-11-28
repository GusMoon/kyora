"""La conversación con la asistente: historial, archivo adjunto, tareas y guardado. Sin Qt.

`send` vuelve al momento; la respuesta llega por `emit({"kind": ...})` desde un hilo:
`token` (trozo de texto), `done` (con `saved` si se creó un documento), `stopped` y `error`.
"""
import logging
import os
import threading
from datetime import datetime

from kyora.ai import documents, prompts
from kyora.ai.client import AiError

log = logging.getLogger("kyora.ai")

REPLY_TOKENS = 2048  # sitio que se reserva para la respuesta
CHARS_PER_TOKEN = 3  # estimación prudente para español
ATTACHMENT_SHARE = 0.65  # del sitio de entrada, lo que puede ocupar un archivo
FOLDER = os.path.join(os.path.expanduser("~"), "Documentos Kyora")  # local: «Documentos» puede estar en OneDrive


def _thread(work):
    threading.Thread(target=work, daemon=True, name="kyora-ai").start()


class AiService:
    def __init__(self, client, emit, folder=FOLDER, clock=datetime.now, runner=_thread):
        """`runner(función)`: cómo se ejecuta en segundo plano (las pruebas la llaman en el acto)."""
        self.client, self.folder = client, folder
        self._emit, self._clock, self._run = emit, clock, runner
        self._lock = threading.RLock()
        self._history = []
        self._attachment = None  # (nombre, texto, recortado)
        self._cancel = None  # threading.Event de la respuesta en curso
        self.last_answer = ""

    # ---------- estado ----------

    @property
    def busy(self):
        return self._cancel is not None

    def history(self):
        with self._lock:
            return list(self._history)

    def input_chars(self):
        """Cuántos caracteres de entrada caben (instrucciones, archivo e historial)."""
        return max(self.client.context - REPLY_TOKENS, 1024) * CHARS_PER_TOKEN

    # ---------- archivo ----------

    def attach(self, path):
        """Lee un archivo para preguntar sobre él. Devuelve `{"name", "chars", "used"}`. Lanza `DocumentError`."""
        text = documents.read_document(path)
        limit = int(self.input_chars() * ATTACHMENT_SHARE)
        name = os.path.basename(path)
        if name.lower().endswith((".csv", ".tsv")):
            summary = documents.table_summary(text)
            if summary:  # va delante: así no se pierde si el archivo se recorta
                text = (f"Cifras ya calculadas con exactitud por el programa (úsalas tal cual, no vuelvas a sumar):\n"
                        f"{summary}\n\nDatos:\n{text}")
        with self._lock:
            self._attachment = (name, text[:limit], len(text) > limit)
        return {"name": name, "chars": len(text), "used": min(len(text), limit)}

    def detach(self):
        with self._lock:
            self._attachment = None

    # ---------- conversación ----------

    def clear(self):
        """Empieza de cero: sin historial ni archivo."""
        self.stop()
        with self._lock:
            self._history, self._attachment, self._cancel, self.last_answer = [], None, None, ""

    def stop(self):
        with self._lock:
            if self._cancel is not None:
                self._cancel.set()

    def _messages(self, task, attachment):
        """El mensaje de sistema y todo el historial reciente que quepa (el último mensaje va siempre)."""
        system = prompts.system_prompt(self._clock(), task, attachment)
        room = self.input_chars() - len(system)
        kept = []
        for message in reversed(self._history):
            room -= len(message["content"])
            if kept and room < 0:
                break
            kept.append(message)
        kept.reverse()
        while len(kept) > 1 and kept[0]["role"] != "user":  # nunca empieza por una respuesta suelta
            kept.pop(0)
        return [{"role": "system", "content": system}, *kept]

    def send(self, text, task=prompts.CHAT):
        text = (text or "").strip()
        if task not in prompts.TASKS:
            raise AiError("bad_task", f"Tarea desconocida: {task}")
        if not text:
            raise AiError("empty", "Escribe un mensaje.")
        with self._lock:
            if self.busy:
                raise AiError("busy", "Espera a que termine la respuesta o detenla.")
            self._cancel = cancel = threading.Event()
            self._history.append({"role": "user", "content": text})
            attachment = self._attachment
            messages = self._messages(task, attachment)
        temperature = prompts.TEMPERATURE[task]
        if attachment:
            temperature = min(temperature, prompts.READING_TEMPERATURE)
        self._run(lambda: self._answer(messages, task, temperature, cancel))

    def _answer(self, messages, task, temperature, cancel):
        parts = []

        def current():
            return self._cancel is cancel  # tras `clear`, lo que quede de esta respuesta ya no cuenta

        def on_text(piece):
            parts.append(piece)
            if current():
                self._emit({"kind": "token", "text": piece})

        try:
            self.client.check()
            stats = self.client.chat(messages, on_text, cancel.is_set, temperature, REPLY_TOKENS)
        except AiError as error:
            self._fail(cancel, parts, error.message)
            return
        except Exception:  # un fallo inesperado no debe dejar la conversación bloqueada
            log.exception("falló la respuesta del modelo")
            self._fail(cancel, parts, "Algo falló al pedir la respuesta.")
            return
        answer = "".join(parts).strip()
        with self._lock:
            if not current():
                return
            self._cancel = None
            if answer:
                self._history.append({"role": "assistant", "content": answer})
                self.last_answer = answer
            else:
                self._history.pop()
        if stats["cancelled"]:
            self._emit({"kind": "stopped"})
        elif not answer:
            self._emit({"kind": "error", "message": "El modelo no respondió nada. Prueba a decirlo de otra forma."})
        else:
            event = {"kind": "done", "stats": stats}
            if task == prompts.DOCUMENT:
                try:
                    event["saved"] = documents.save_document(answer, self.folder, "docx")
                except documents.DocumentError as error:
                    event["save_error"] = str(error)
            self._emit(event)

    def _fail(self, cancel, parts, message):
        with self._lock:
            if self._cancel is not cancel:
                return
            self._cancel = None
            self._history.pop()  # la pregunta sin respuesta no se queda en el historial
        self._emit({"kind": "error", "message": message, "partial": bool(parts)})

    # ---------- guardar ----------

    def save(self, kind="docx"):
        """Guarda la última respuesta. Devuelve la ruta. Lanza `DocumentError`."""
        return documents.save_document(self.last_answer, self.folder, kind)
