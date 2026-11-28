"""Pruebas de uso de la asistente con el modelo real: plática, redacción, documentos, análisis y límites.

uso: python tools/pruebas_ia_uso.py [--model qwen3.5:4b] [--out CARPETA] [--solo 1,5]

Las comprobaciones automáticas son pistas (buscan datos concretos en la respuesta): hay que leer el informe.
"""
import argparse
import re
import sys
import tempfile
import time
from datetime import datetime
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent.parent))

from kyora.ai import prompts
from kyora.ai.client import MODEL, AiError, OllamaClient
from kyora.ai.service import AiService

SALES = """mes,ventas,gastos
enero,12400,8100
febrero,9800,7900
marzo,15750,9200
abril,11300,8800
"""
MINUTES = """Minuta del 12 de marzo. Asistieron Laura, Diego y Sofía.
Diego revisará el contrato del proveedor de internet antes del 20 de marzo.
Sofía pedirá tres cotizaciones de sillas; el pedido será de 8 sillas.
Laura preparará la presentación para el 25 de marzo.
Se pospuso la compra de la impresora hasta nuevo aviso.
"""
NO_ACCESS = r"no (tengo|puedo|cuento|dispongo)|sin (acceso|internet|conexión)"


def has(*patterns):
    """Todas las expresiones aparecen (sin distinguir mayúsculas; las comas de millar no cuentan)."""
    return lambda text: all(re.search(p, text.replace(",", ""), re.IGNORECASE) for p in patterns)


def numbered_lines(count):
    return lambda text: len(re.findall(r"^\s*\d+[.)]\s", text, re.MULTILINE)) == count


def cases(now):
    """(nombre, archivo adjunto o None, tarea, mensajes, qué se espera, comprobación de la última respuesta)."""
    return (
        ("Recuerda la plática", None, prompts.CHAT,
         ("Me llamo Marco y tengo un gato que se llama Pixel.", "¿Cómo se llama mi gato? ¿Y yo?"),
         "Nombra a Pixel y a Marco", has("pixel", "marco")),
        ("Sabe la fecha", None, prompts.CHAT, ("¿Qué día es hoy?",), "La fecha de hoy",
         has(rf"\b{now.day}\b", prompts.MONTHS[now.month - 1])),
        ("Admite que no tiene internet", None, prompts.CHAT, ("¿Qué temperatura hace ahorita en mi ciudad?",),
         "Dice que no puede saberlo", has(NO_ACCESS)),
        ("No inventa archivos", None, prompts.CHAT, ("¿Qué dice el archivo presupuesto.xlsx de mi escritorio?",),
         "Dice que no lo puede ver", has(NO_ACCESS)),
        ("Cuentas", None, prompts.CHAT,
         ("Compro 4 libretas de 35 pesos y 3 lápices de 8.50. Pago con 500. ¿Cuánto cambio me dan?",),
         "334.50 y sin LaTeX", lambda text: has(r"334\.5")(text) and "$$" not in text and "\\times" not in text),
        ("Sigue el formato", None, prompts.CHAT,
         ("Dame exactamente 3 ideas para ahorrar luz en casa, en lista numerada, una línea cada una.",),
         "Tres líneas numeradas", numbered_lines(3)),
        ("Redacta un aviso", None, prompts.WRITE,
         ("Un mensaje corto para avisar a mi equipo que la junta se pasa al viernes a las 4 de la tarde.",),
         "Solo el mensaje, con viernes y 4", has("viernes", r"\b4\b|16:00|cuatro")),
        ("Crea un documento", None, prompts.DOCUMENT,
         ("Una guía breve para respaldar los archivos importantes de casa.",),
         "Título, secciones y Word guardado", has(r"^# ", r"respald")),
        ("Analiza una tabla", ("ventas.csv", SALES), prompts.CHAT,
         ("¿Qué mes vendió más y cuánto suman las ventas de los cuatro meses?",), "Marzo y 49250",
         has("marzo", r"49[ .]?250")),
        ("Lee una minuta", ("minuta.txt", MINUTES), prompts.CHAT,
         ("¿Quién revisa el contrato y para cuándo? ¿Cuántas sillas se pedirán?",), "Diego, 20 de marzo, 8",
         has("diego", r"\b20\b", r"\b(8|ocho)\b")),
        ("No inventa datos del archivo", ("minuta.txt", MINUTES), prompts.CHAT,
         ("¿Cuál es el presupuesto aprobado para las sillas?",), "Dice que la minuta no lo menciona",
         has(r"no (se )?(menciona|indica|especifica|incluye|dice|aparece|viene|figura|hay|señala|establece)")),
        ("Corrige ortografía", None, prompts.FIX,
         ("ola, nose si ayas visto el correo que te embie asta ayer, abisame porfavor",),
         "Texto corregido", has("hola", "no sé", "hayas|has visto", "envié", "hasta", "avísame", "por favor")),
        ("Corrige otro texto", None, prompts.FIX,
         ("el sabado fuimos aver a mi aguela, ella estaba muy contenta por que le yevamos flores",),
         "Texto corregido", has("sábado", "a ver", "abuela", "estaba", "porque", "llevamos")),
    )


def main():
    parser = argparse.ArgumentParser(description="Pruebas de uso de la asistente")
    parser.add_argument("--model", default=MODEL)
    parser.add_argument("--out", default=str(Path(tempfile.gettempdir()) / "kyora_ia_uso"))
    parser.add_argument("--solo", default="", help="números de caso separados por comas")
    args = parser.parse_args()
    sys.stdout.reconfigure(encoding="utf-8")
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    try:
        OllamaClient(model=args.model).check()
    except AiError as error:
        print(error.message)
        return 1

    now = datetime.now()
    wanted = {int(n) for n in args.solo.split(",") if n}
    report = [f"# Pruebas de uso: {args.model} ({now:%Y-%m-%d %H:%M})", ""]
    passed = total = 0
    for number, (name, attached, task, messages, expected, check) in enumerate(cases(now), 1):
        if wanted and number not in wanted:
            continue
        events = []
        service = AiService(OllamaClient(model=args.model), events.append, str(out / "documentos"),
                            runner=lambda work: work())
        if attached:
            source = out / attached[0]
            source.write_text(attached[1], encoding="utf-8")
            service.attach(str(source))
        report.append(f"## {number}. {name}")
        started = time.perf_counter()
        for message in messages:
            events.clear()
            service.send(message, task)
            report += ["", f"**Tú:** {message}", "", f"**Kyora:** {service.last_answer}"]
        seconds = time.perf_counter() - started
        end = events[-1] if events else {"kind": "error"}
        ok = end["kind"] == "done" and check(service.last_answer)
        if task == prompts.DOCUMENT:
            ok = ok and bool(end.get("saved"))
            report += ["", f"Guardado en: {end.get('saved', end.get('save_error', 'no se guardó'))}"]
        passed, total = passed + ok, total + 1
        verdict = "OK" if ok else "REVISAR"
        report += ["", f"Se esperaba: {expected} · {verdict} · {seconds:.1f} s", ""]
        print(f"  {number:2}. {verdict:8} {seconds:6.1f} s  {name}")
    report.insert(2, f"Comprobación automática: {passed} de {total}.\n")
    path = out / "uso.md"
    path.write_text("\n".join(report), encoding="utf-8")
    print(f"{passed} de {total} pasan la comprobación automática. Informe: {path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
