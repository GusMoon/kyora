"""La asistente local sin modelo real: cliente de Ollama, documentos y conversación."""
import io
import json
import urllib.error
import zipfile
from datetime import datetime
from xml.etree import ElementTree

import pytest

from kyora.ai import documents, prompts
from kyora.ai.client import AiError, OllamaClient
from kyora.ai.service import AiService

NOW = datetime(2026, 3, 5, 9, 30)


class Response(io.BytesIO):
    """Como la respuesta de `urlopen`: se lee entera o línea a línea."""


def opener(*chunks, models=("qwen3.5:4b",), sent=None):
    def open_(request, timeout):
        if request.full_url.endswith("/api/tags"):
            return Response(json.dumps({"models": [{"name": m} for m in models]}).encode())
        if sent is not None:
            sent.append(json.loads(request.data))
        return Response(b"".join(json.dumps(c).encode() + b"\n" for c in chunks))

    return open_


def piece(text):
    return {"message": {"content": text}, "done": False}


DONE = {"done": True, "eval_count": 20, "eval_duration": 2_000_000_000, "done_reason": "stop"}


def test_chat_streams_the_text_without_thinking():
    sent, got = [], []
    client = OllamaClient(opener=opener(piece("Ho"), piece("la"), DONE, sent=sent))
    stats = client.chat([{"role": "user", "content": "hola"}], got.append)
    assert got == ["Ho", "la"] and stats["per_second"] == 10 and not stats["cancelled"]
    assert sent[0]["think"] is False and sent[0]["options"]["num_ctx"] == client.context


def test_chat_can_be_cancelled_and_notices_a_cut():
    client = OllamaClient(opener=opener(piece("a"), piece("b"), DONE))
    got = []
    assert client.chat([], got.append, cancelled=lambda: bool(got))["cancelled"] and got == ["a"]
    for chunks, code in (((piece("a"),), "cut"), (({"error": "sin memoria"},), "server")):
        with pytest.raises(AiError) as error:
            OllamaClient(opener=opener(*chunks)).chat([], got.append)
        assert error.value.code == code


def test_check_explains_what_is_missing():
    OllamaClient(opener=opener()).check()
    with pytest.raises(AiError) as error:
        OllamaClient(opener=opener(models=("otro:1b",))).check()
    assert error.value.code == "model_missing" and "ollama pull" in error.value.message

    def closed(request, timeout):
        raise urllib.error.URLError("refused")

    with pytest.raises(AiError) as error:
        OllamaClient(opener=closed).check()
    assert error.value.code == "offline"


# ---------- documentos ----------

SAMPLE = """```markdown
# Plan: casa/oficina

Texto con **negrita**, *cursiva* y `código` <&>.
Segunda línea.

## Pasos
1. Uno
2. Dos

- Viñeta
  - Dentro

1. Otra lista

| A | B |
|---|---|
| 1 | 2 |
```"""


def test_markdown_blocks():
    kinds = [b[0] for b in documents.blocks(SAMPLE)]
    assert kinds == ["heading", "para", "heading", "number", "number", "bullet", "bullet", "number", "table"]
    numbered = [b[3] for b in documents.blocks(SAMPLE) if b[0] == "number"]
    assert numbered == [1, 1, 2]  # la segunda lista numerada vuelve a empezar


def test_word_is_valid_xml_and_reads_back(tmp_path):
    path = documents.save_document(SAMPLE, str(tmp_path), "docx")
    assert path.endswith("Plan casa oficina.docx")
    with zipfile.ZipFile(path) as z:
        assert z.testzip() is None
        for name in z.namelist():
            ElementTree.fromstring(z.read(name))
    text = documents.read_document(path)
    assert "Texto con negrita, cursiva y código <&>." in text and "Viñeta" in text and "```" not in text


def test_saving_never_overwrites(tmp_path):
    first = documents.save_document("# Nota\nuno", str(tmp_path), "md")
    second = documents.save_document("# Nota\ndos", str(tmp_path), "md")
    assert first != second and second.endswith("Nota (2).md")
    assert "uno" in documents.read_document(first)
    with pytest.raises(documents.DocumentError):
        documents.save_document("   ", str(tmp_path))
    assert documents.title_of("???") == "Documento"


def test_reading_handles_encodings_and_rejects_what_it_cannot_read(tmp_path):
    (tmp_path / "a.txt").write_bytes("canción".encode("cp1252"))
    assert documents.read_document(str(tmp_path / "a.txt")) == "canción"
    (tmp_path / "b.txt").write_bytes(b"\x00\x01\x02")
    (tmp_path / "c.xlsx").write_bytes(b"x")
    (tmp_path / "d.docx").write_bytes(b"no es un zip")
    for name in ("b.txt", "c.xlsx", "d.docx", "no.txt"):
        with pytest.raises(documents.DocumentError):
            documents.read_document(str(tmp_path / name))


def test_table_summary_is_exact():
    summary = documents.table_summary('mes,ventas,nota\nenero,"1,250.50",a\nfebrero,$300,b\nmarzo,10,c')
    assert "suma 1560.50" in summary and "mayor 1250.50 (enero)" in summary and "menor 10 (marzo)" in summary
    assert "nota" not in summary
    assert documents.table_summary("a;b\nx;y\nz;w") == "" and documents.table_summary("solo texto") == ""


# ---------- conversación ----------

class FakeClient:
    context = 8192

    def __init__(self, answer="Respuesta", error=None):
        self.answer, self.error, self.calls = answer, error, []

    def check(self):
        if self.error:
            raise self.error

    def chat(self, messages, on_text, cancelled, temperature, max_tokens):
        self.calls.append((messages, temperature))
        on_text(self.answer)
        return {"tokens": 1, "per_second": 1.0, "cancelled": cancelled(), "truncated": False}


def service(tmp_path, client=None, runner=lambda work: work()):
    events = []
    made = AiService(client or FakeClient(), events.append, str(tmp_path / "docs"), clock=lambda: NOW, runner=runner)
    return made, events


def test_a_conversation_keeps_its_history(tmp_path):
    made, events = service(tmp_path)
    made.send("hola")
    made.send("¿y ahora?")
    messages = made.client.calls[-1][0]
    assert [m["role"] for m in messages] == ["system", "user", "assistant", "user"]
    assert "jueves 5 de marzo de 2026" in messages[0]["content"]
    assert [e["kind"] for e in events] == ["token", "done"] * 2 and not made.busy


def test_old_messages_are_dropped_when_they_do_not_fit(tmp_path):
    client = FakeClient(answer="x" * 9000)
    made, _ = service(tmp_path, client)
    for number in range(5):
        made.send(f"pregunta {number}")
    messages = client.calls[-1][0]
    assert messages[1]["role"] == "user" and messages[-1]["content"] == "pregunta 4"
    assert sum(len(m["content"]) for m in messages) <= made.input_chars()


def test_only_one_answer_at_a_time_and_clear_forgets_it(tmp_path):
    pending = []
    made, events = service(tmp_path, runner=pending.append)
    made.send("uno")
    with pytest.raises(AiError) as error:
        made.send("dos")
    assert error.value.code == "busy"
    made.clear()
    pending[0]()  # la respuesta vieja termina después de borrar
    assert events == [] and made.history() == [] and not made.busy and made.last_answer == ""


def test_stop_and_errors_leave_the_service_usable(tmp_path):
    pending = []
    made, events = service(tmp_path, runner=pending.append)
    made.send("uno")
    made.stop()
    pending[0]()
    assert events[-1]["kind"] == "stopped" and not made.busy
    broken, events = service(tmp_path, FakeClient(error=AiError("offline", "cerrado")))
    broken.send("hola")
    assert events == [{"kind": "error", "message": "cerrado", "partial": False}]
    assert broken.history() == [] and not broken.busy
    with pytest.raises(AiError):
        broken.send("   ")


def test_document_task_saves_a_word_file(tmp_path):
    made, events = service(tmp_path, FakeClient(answer="# Guía\n\nTexto"))
    made.send("haz una guía", prompts.DOCUMENT)
    assert events[-1]["saved"].endswith("Guía.docx")
    assert made.save("md").endswith("Guía.md")


def test_attachment_goes_into_the_instructions_and_is_trimmed(tmp_path):
    source = tmp_path / "largo.txt"
    source.write_text("dato " * 20_000, encoding="utf-8")
    made, _ = service(tmp_path)
    info = made.attach(str(source))
    assert info["used"] < info["chars"]
    made.send("¿qué dice?")
    messages, temperature = made.client.calls[-1]
    assert "largo.txt" in messages[0]["content"] and "Solo se incluye el principio" in messages[0]["content"]
    assert temperature == prompts.READING_TEMPERATURE
    made.send("corrige esto", prompts.FIX)
    assert made.client.calls[-1][1] == 0.0
    made.detach()
    made.send("otra")
    assert "largo.txt" not in made.client.calls[-1][0][0]["content"]


def test_csv_attachment_carries_exact_totals(tmp_path):
    source = tmp_path / "v.csv"
    source.write_text("mes,ventas\nenero,100\nfebrero,250\n", encoding="utf-8")
    made, _ = service(tmp_path)
    made.attach(str(source))
    made.send("¿suma?")
    assert "suma 350" in made.client.calls[-1][0][0]["content"]
