"""Las categorías del Server (Imágenes, Audio, Videos y Documentos) y las cuentas que hace la vista del Server: cuántos
archivos y cuánto ocupa cada una, y qué se puede quitar de la nube sin perder nada. Funciones puras."""
from pathlib import Path

CATEGORIES = (("images", "Imágenes"), ("audio", "Audio"), ("video", "Videos"), ("docs", "Documentos"))
KEPT = 1  # attachments.kept: guardado en esta PC


def category_of(mime):
    """La categoría de un tipo MIME: lo que no es imagen, audio ni video (PDF, zip, texto…) es «docs»."""
    mime = (mime or "").lower()
    for prefix, key in (("image/", "images"), ("audio/", "audio"), ("video/", "video")):
        if mime.startswith(prefix):
            return key
    return "docs"


def items(messages):
    """Cada archivo de los envíos, con su envío: [(mensaje, adjunto)], del más nuevo al más antiguo."""
    rows = [(m, a) for m in messages for a in m.get("attachments") or ()]
    rows.sort(key=lambda row: (row[0].get("sent_at") or row[0].get("created_at") or ""), reverse=True)
    return rows


def summary(messages):
    """{categoría: {count, bytes, share}}: `share` es su parte de todo lo guardado (0 a 1)."""
    out = {key: {"count": 0, "bytes": 0, "share": 0.0} for key, _ in CATEGORIES}
    for _message, att in items(messages):
        slot = out[category_of(att.get("mime_type"))]
        slot["count"] += 1
        slot["bytes"] += int(att.get("size_bytes") or 0)
    total = sum(slot["bytes"] for slot in out.values())
    for slot in out.values():
        slot["share"] = slot["bytes"] / total if total else 0.0
    return out


def message_category(message):
    """La categoría de un envío: la de su primer archivo."""
    atts = message.get("attachments") or ()
    return category_of(atts[0].get("mime_type")) if atts else "docs"


def cleanable(message, exists=lambda path: Path(path).is_file()):
    """¿Se puede quitar de la nube sin perder nada? Ya salió, sigue en la nube y todos sus archivos están en esta PC."""
    atts = message.get("attachments") or ()
    return (message.get("status") == "sent" and bool(message.get("cloud", 1)) and bool(atts)
            and all(a.get("kept") == KEPT and a.get("local_path") and exists(a["local_path"]) for a in atts))


def clean_plan(messages, category=None, exists=lambda path: Path(path).is_file()):
    """(envíos que se quitarían de la nube, bytes que se liberarían) en `category` (None: todas)."""
    chosen = [m for m in messages if cleanable(m, exists) and (category is None or message_category(m) == category)]
    return chosen, sum(int(a.get("size_bytes") or 0) for m in chosen for a in m["attachments"])
