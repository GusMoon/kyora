"""Texto para buscar y comparar (sin Qt ni disco)."""
import unicodedata


def normalize(text):
    """Sin tildes ni mayúsculas, para buscar y comparar nombres."""
    text = unicodedata.normalize("NFKD", text or "")
    return "".join(c for c in text if not unicodedata.combining(c)).casefold()
