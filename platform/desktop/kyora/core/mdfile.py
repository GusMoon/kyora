"""Archivos Markdown con metadatos: un front matter mínimo (sin PyYAML), lectura y guardado seguro.

Los metadatos son líneas `clave: valor` y listas `[a, b]`.
"""
import os

META_ORDER = ("creada", "actualizada")  # estas van primero; las demás, en el orden en que lleguen


def _value(text):
    text = text.strip()
    if text.startswith("[") and text.endswith("]") and not text.startswith("[["):
        return [x.strip() for x in text[1:-1].split(",") if x.strip()]
    return text


def _render(value):
    if isinstance(value, (list, tuple)):
        return "[" + ", ".join(value) + "]"
    return "" if value is None else str(value)


def split_front(text):
    """(metadatos, cuerpo). Si no hay front matter, metadatos vacíos y el texto entero."""
    if not text.startswith("---"):
        return {}, text
    lines = text.splitlines(keepends=True)
    if lines[0].strip() != "---":
        return {}, text
    for end in range(1, len(lines)):
        if lines[end].strip() == "---":
            meta = {}
            for line in lines[1:end]:
                if ":" in line:
                    key, _, value = line.partition(":")
                    meta[key.strip()] = _value(value)
            return meta, "".join(lines[end + 1:]).lstrip("\n")
    return {}, text


def join_front(meta, body):
    """Texto del archivo: los metadatos (primero los de META_ORDER, y después los demás) y el cuerpo."""
    if not meta:
        return body
    keys = [k for k in META_ORDER if k in meta] + [k for k in meta if k not in META_ORDER]
    head = "".join(f"{k}: {_render(meta[k])}".rstrip() + "\n" for k in keys)
    return f"---\n{head}---\n{body.lstrip(chr(10))}"


def read_note(path):
    with open(path, encoding="utf-8") as f:
        text = f.read()
    meta, body = split_front(text)
    return {"meta": meta, "body": body, "mtime": os.path.getmtime(path)}


def write_atomic(path, text):
    """Guardado seguro: se escribe en un archivo aparte, se fuerza a disco y se cambia de golpe por el original.
    Si algo falla a mitad, el original queda intacto."""
    tmp = f"{path}.kyora-tmp"
    with open(tmp, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, path)
