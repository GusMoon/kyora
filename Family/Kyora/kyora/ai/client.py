"""El cliente de Ollama: comprueba que esté listo y pide respuestas que llegan poco a poco. Solo `urllib`.

Todo error sale como `AiError`, con un mensaje en español que dice qué hacer.
"""
import json
import urllib.error
import urllib.request

URL = "http://127.0.0.1:11434"
MODEL = "qwen3.5:4b"
CONTEXT = 8192  # tokens que el modelo tiene presentes (pregunta, historial, archivo y respuesta)
CHECK_TIMEOUT = 5
TIMEOUT = 300  # sin recibir nada durante este tiempo, se da por perdida
OFFLINE = "Ollama no está abierto. Ábrelo desde el menú Inicio y vuelve a intentarlo."


class AiError(Exception):
    def __init__(self, code, message):
        super().__init__(message)
        self.code, self.message = code, message


def _urlopen(request, timeout):
    return urllib.request.urlopen(request, timeout=timeout)


class OllamaClient:
    def __init__(self, url=URL, model=MODEL, context=CONTEXT, opener=_urlopen):
        """`opener(request, timeout)`: lo que abre la conexión (las pruebas ponen uno falso)."""
        self.url, self.model, self.context = url, model, context
        self._open = opener

    def _send(self, path, body=None, timeout=TIMEOUT):
        data = None if body is None else json.dumps(body).encode("utf-8")
        request = urllib.request.Request(self.url + path, data=data, headers={"Content-Type": "application/json"})
        try:
            return self._open(request, timeout)
        except urllib.error.HTTPError as err:
            raise self._http_error(err) from err
        except TimeoutError as err:
            raise AiError("timeout", "El modelo tardó demasiado en responder.") from err
        except (urllib.error.URLError, OSError) as err:
            raise AiError("offline", OFFLINE) from err

    def _missing(self):
        return AiError("model_missing", f"Falta el modelo. Descárgalo con: ollama pull {self.model}")

    def _http_error(self, err):
        if err.code == 404:
            return self._missing()
        try:
            detail = json.loads(err.read().decode("utf-8", errors="replace")).get("error", "")
        except (ValueError, OSError, AttributeError):
            detail = ""
        return AiError("server", f"Ollama respondió con un error {err.code}. {detail}".strip())

    def check(self):
        """Lanza `AiError` si Ollama no está abierto o falta el modelo."""
        try:
            with self._send("/api/tags", timeout=CHECK_TIMEOUT) as response:
                names = [m.get("name", "") for m in json.load(response).get("models", [])]
        except (ValueError, OSError) as err:
            raise AiError("offline", OFFLINE) from err
        if self.model not in names and f"{self.model}:latest" not in names:
            raise self._missing()

    def chat(self, messages, on_text, cancelled=lambda: False, temperature=0.7, max_tokens=2048):
        """Pide una respuesta; llama a `on_text(trozo)` según llega. Si `cancelled()`, corta y deja de pedir.

        Devuelve `{"tokens": n, "per_second": v, "cancelled": bool, "truncated": bool}`.
        """
        body = {"model": self.model, "messages": messages, "stream": True, "think": False, "keep_alive": "10m",
                "options": {"num_ctx": self.context, "temperature": temperature, "num_predict": max_tokens}}
        stats = {"tokens": 0, "per_second": 0.0, "cancelled": False, "truncated": False}
        try:
            with self._send("/api/chat", body) as response:
                for line in response:
                    if cancelled():
                        stats["cancelled"] = True
                        return stats  # al cerrar la conexión, Ollama deja de generar
                    chunk = json.loads(line)
                    if "error" in chunk:
                        raise AiError("server", f"Ollama: {chunk['error']}")
                    text = (chunk.get("message") or {}).get("content")
                    if text:
                        on_text(text)
                    if chunk.get("done"):
                        seconds = (chunk.get("eval_duration") or 0) / 1e9
                        stats["tokens"] = chunk.get("eval_count", 0)
                        stats["per_second"] = stats["tokens"] / seconds if seconds else 0.0
                        stats["truncated"] = chunk.get("done_reason") == "length"
                        return stats
        except TimeoutError as err:
            raise AiError("timeout", "El modelo tardó demasiado en responder.") from err
        except (OSError, ValueError) as err:
            raise AiError("cut", "La respuesta se cortó. Comprueba que Ollama siga abierto.") from err
        raise AiError("cut", "La respuesta se cortó antes de terminar.")
