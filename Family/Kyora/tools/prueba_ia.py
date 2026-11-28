"""Prueba de humo de la IA local (Ollama): ¿este modelo sirve en esta PC? Solo usa la biblioteca estándar.

uso: python tools/prueba_ia.py [--model qwen3.5:4b] [--ctx 4096] [--out CARPETA]

Mide carga, velocidad y RAM, comprueba que el modelo no «piense en voz alta» y guarda seis respuestas en español
para calificarlas a mano. Sale con código 0 si todo lo medible aprueba.
"""
import argparse
import ctypes
import json
import statistics
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path

URL = "http://127.0.0.1:11434"
TIMEOUT = 600
GB = 1024**3

QUESTIONS = (
    ("Presentación", "Preséntate en tres frases: quién eres y en qué me puedes ayudar."),
    ("Resumen", ("Resume en tres viñetas: «La reunión del lunes se movió al jueves a las 10. Ana entregará el "
                 "presupuesto antes del miércoles. Se acordó comprar dos monitores y revisar el contrato de "
                 "internet, que vence en diciembre.»")),
    ("Correo formal", "Redacta un correo formal y breve para pedir a un proveedor una cotización de 5 teclados."),
    ("Documento", ("Escribe en Markdown un documento corto con título y tres secciones sobre cómo organizar los "
                   "archivos de una computadora.")),
    ("Cálculo", "Compro 3 cuadernos de 28 pesos y 2 plumas de 12.50. Pago con 200. ¿Cuánto me devuelven? Explica."),
    ("Ortografía", ("Corrige la ortografía y los acentos, y devuelve solo el texto corregido: «ayer fui ala tienda "
                    "a comprar pan pero no avia, asi que regrese mas tarde y tambien compre leche».")),
)


def available_ram():
    """Bytes de RAM libres en Windows."""
    class Status(ctypes.Structure):
        _fields_ = [("length", ctypes.c_ulong), ("load", ctypes.c_ulong), ("total", ctypes.c_ulonglong),
                    ("available", ctypes.c_ulonglong), ("rest", ctypes.c_ulonglong * 5)]

    status = Status(length=ctypes.sizeof(Status))
    ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(status))
    return status.available


class LowestRam:
    """Anota la RAM libre mínima mientras dura el bloque."""

    def __enter__(self):
        self.lowest = available_ram()
        self._stop = threading.Event()
        self._thread = threading.Thread(target=self._watch, daemon=True)
        self._thread.start()
        return self

    def _watch(self):
        while not self._stop.wait(0.2):
            self.lowest = min(self.lowest, available_ram())

    def __exit__(self, *_):
        self._stop.set()
        self._thread.join()


def request(path, body=None):
    data = None if body is None else json.dumps(body).encode("utf-8")
    req = urllib.request.Request(URL + path, data=data, headers={"Content-Type": "application/json"})
    return urllib.request.urlopen(req, timeout=TIMEOUT)


def chat(model, prompt, ctx, predict=300):
    """Una respuesta en vivo. Devuelve texto, segundos hasta la primera palabra, si pensó y las cifras del final."""
    body = {"model": model, "stream": True, "think": False, "keep_alive": "5m",
            "messages": [{"role": "user", "content": prompt}],
            "options": {"num_ctx": ctx, "num_predict": predict, "temperature": 0.7, "seed": 42}}
    began = time.perf_counter()
    first, text, thought, last = None, [], False, {}
    with request("/api/chat", body) as response:
        for line in response:
            chunk = json.loads(line)
            if "error" in chunk:
                raise RuntimeError(chunk["error"])
            message = chunk.get("message", {})
            thought |= bool(message.get("thinking"))
            if message.get("content"):
                if first is None:
                    first = time.perf_counter() - began
                text.append(message["content"])
            if chunk.get("done"):
                last = chunk
    answer = "".join(text)
    return {"text": answer, "first": first, "thought": thought or "<think>" in answer, "stats": last}


def per_second(stats, kind):
    """Tokens por segundo de `eval` (respuesta) o `prompt_eval` (lectura); Ollama da las duraciones en ns."""
    duration = stats.get(f"{kind}_duration") or 0
    return stats.get(f"{kind}_count", 0) / (duration / 1e9) if duration else 0.0


def main():
    parser = argparse.ArgumentParser(description="Prueba de la IA local")
    parser.add_argument("--model", default="qwen3.5:4b")
    parser.add_argument("--ctx", type=int, default=4096)
    parser.add_argument("--out", default=str(Path(tempfile.gettempdir()) / "kyora_ia"))
    args = parser.parse_args()
    sys.stdout.reconfigure(encoding="utf-8")

    try:
        with request("/api/tags") as response:
            installed = [m["name"] for m in json.load(response)["models"]]
    except (urllib.error.URLError, OSError) as error:
        print(f"Ollama no responde en {URL}: {error}")
        return 1
    if args.model not in installed:
        print(f"Falta el modelo. Descárgalo con: ollama pull {args.model}  (instalados: {installed})")
        return 1

    with request("/api/generate", {"model": args.model, "keep_alive": 0}) as response:
        response.read()
    time.sleep(2)
    free_before = available_ram()
    print(f"Modelo {args.model}, contexto {args.ctx}. RAM libre antes: {free_before / GB:.1f} GB")

    with LowestRam() as ram:
        cold = chat(args.model, "Di «hola» y nada más.", args.ctx, 20)
        load = (cold["stats"].get("load_duration") or 0) / 1e9
        warm = [chat(args.model, f"Cuéntame en un párrafo qué hace un sistema operativo (intento {i}).", args.ctx)
                for i in range(1, 4)]
        filler = "El equipo revisó el avance semanal, anotó los pendientes y acordó las fechas de entrega. " * 75
        long = chat(args.model, f"Prueba {time.time()}. {filler}\nResume el texto anterior en una frase.",
                    args.ctx, 80)
        answers = [(title, chat(args.model, prompt, args.ctx, 400), prompt) for title, prompt in QUESTIONS]
        with request("/api/ps") as response:
            running = json.load(response)["models"]

    everything = [cold, long, *warm, *(a for _, a, _ in answers)]
    speed = statistics.median(per_second(r["stats"], "eval") for r in warm)
    first = statistics.median(r["first"] if r["first"] is not None else TIMEOUT for r in warm)
    reading = per_second(long["stats"], "prompt_eval")
    on_gpu = sum(m.get("size_vram", 0) for m in running)
    size = sum(m.get("size", 0) for m in running)

    checks = (
        ("Todo en el procesador", on_gpu == 0, f"{on_gpu / GB:.1f} GB en gráfica"),
        ("Sin pensar en voz alta", not any(r["thought"] for r in everything), ""),
        ("Respuestas con texto", all(r["text"].strip() for r in everything), ""),
        ("Velocidad >= 6 tokens/s", speed >= 6, f"{speed:.1f} tokens/s"),
        ("Primera palabra <= 3 s", first <= 3, f"{first:.2f} s"),
        ("Carga en frío <= 30 s", load <= 30, f"{load:.1f} s"),
        ("Lectura >= 30 tokens/s", reading >= 30,
         f"{reading:.0f} tokens/s ({long['stats'].get('prompt_eval_count', 0)} tokens)"),
        ("RAM libre mínima >= 1 GB", ram.lowest >= GB, f"{ram.lowest / GB:.2f} GB"),
    )
    for name, passed, detail in checks:
        print(f"  {'OK   ' if passed else 'FALLA'}  {name:28} {detail}")
    print(f"  El modelo ocupa {size / GB:.1f} GB en memoria")

    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    report = [f"# Respuestas de {args.model}", "", "Califica cada una con 0, 1 o 2. Aprueba con 10 de 12.", ""]
    for title, answer, prompt in answers:
        report += [f"## {title}", "", f"> {prompt}", "", answer["text"].strip(), "", "Calificación: ", ""]
    path = out / "calidad.md"
    path.write_text("\n".join(report), encoding="utf-8")
    print(f"Respuestas en español: {path}")
    return 0 if all(passed for _, passed, _ in checks) else 1


if __name__ == "__main__":
    sys.exit(main())
