"""Documentos de la asistente: leer un archivo para analizarlo y guardar una respuesta como Word o Markdown.

El Word (.docx) se escribe a mano (es un zip con XML): títulos, párrafos, listas, tablas, negrita, cursiva y código.
"""
import csv
import html
import os
import re
import zipfile
from decimal import Decimal
from xml.sax.saxutils import escape

TEXT_EXT = {".txt", ".md", ".markdown", ".csv", ".tsv", ".json", ".log", ".ini", ".yaml", ".yml", ".xml", ".py",
            ".js", ".ts", ".html", ".css", ".bat", ".ps1", ".sql"}
READABLE = sorted(TEXT_EXT | {".docx", ".pdf"})
MAX_BYTES = 20_000_000
MAX_CHARS = 200_000  # más que esto no cabe en el modelo: no hace falta leerlo
KINDS = ("docx", "md")


class DocumentError(ValueError):
    """No se pudo leer o guardar; el mensaje es para la persona."""


# ---------- leer ----------

def _read_plain(path):
    with open(path, "rb") as f:
        data = f.read(MAX_CHARS * 4)
    if data.startswith((b"\xff\xfe", b"\xfe\xff")):
        return data.decode("utf-16", errors="replace")
    if b"\x00" in data:
        raise DocumentError("Ese archivo no es de texto.")
    try:
        return data.decode("utf-8-sig")
    except UnicodeDecodeError:
        return data.decode("cp1252", errors="replace")


def _read_docx(path):
    with zipfile.ZipFile(path) as z:
        xml = z.read("word/document.xml").decode("utf-8", errors="replace")
    xml = re.sub(r"</w:tc>", "\t", xml)
    xml = re.sub(r"</w:p>(?!\t)|</w:tr>|<w:br\s*/>", "\n", xml)
    xml = re.sub(r"<w:tab\s*/>", "\t", xml)
    return html.unescape(re.sub(r"<[^>]+>", "", xml))


def _read_pdf(path):
    import pypdfium2 as pdfium  # solo se carga al leer un PDF

    doc = pdfium.PdfDocument(path)
    try:
        pages, size = [], 0
        for index in range(len(doc)):
            pages.append(doc[index].get_textpage().get_text_range())
            size += len(pages[-1])
            if size >= MAX_CHARS:
                break
        return "\n".join(pages)
    finally:
        doc.close()


def read_document(path):
    """El texto de un archivo (texto, Markdown, CSV, Word o PDF). Lanza `DocumentError`."""
    ext = os.path.splitext(path)[1].lower()
    if ext not in READABLE:
        raise DocumentError(f"Todavía no leo archivos {ext or 'sin extensión'}. Sirven texto, CSV, Word y PDF.")
    try:
        if os.path.getsize(path) > MAX_BYTES:
            raise DocumentError("El archivo pesa más de 20 MB.")
        if ext == ".docx":
            text = _read_docx(path)
        elif ext == ".pdf":
            text = _read_pdf(path)
        else:
            text = _read_plain(path)
    except DocumentError:
        raise
    except Exception as error:  # un archivo dañado o protegido puede fallar de muchas formas
        raise DocumentError("No pude leer el archivo (¿está dañado, abierto o protegido?).") from error
    text = text.replace("\r\n", "\n").strip()[:MAX_CHARS]
    if not text:
        raise DocumentError("No encontré texto en el archivo (un PDF escaneado son solo imágenes).")
    return text


# ---------- cifras de una tabla ----------

_NUMBER = re.compile(r"-?\$?\s?(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?")


def _number(cell):
    """`"$1,250.50"` -> Decimal("1250.50"); None si la celda no es un número."""
    cell = cell.strip()
    return Decimal(re.sub(r"[$,\s]", "", cell)) if _NUMBER.fullmatch(cell) else None


def table_summary(text):
    """Sumas, mayores y menores de las columnas numéricas de un CSV o TSV, calculados por el programa (el modelo se
    equivoca al sumar). Devuelve "" si no hay nada que calcular."""
    lines = [line for line in text.split("\n") if line.strip()]
    if len(lines) < 3:
        return ""
    delimiter = max(",;\t", key=lines[0].count)
    header, *rows = list(csv.reader(lines, delimiter=delimiter))
    rows = [r for r in rows if len(r) == len(header)]
    columns = [[_number(r[i]) for r in rows] for i in range(len(header))]
    numeric = [i for i, values in enumerate(columns) if rows and all(v is not None for v in values)]
    if not numeric:
        return ""
    label = next((i for i in range(len(header)) if i not in numeric), None)

    def row_name(index):
        return f" ({rows[index][label].strip()})" if label is not None else f" (fila {index + 1})"

    out = [f"Filas de datos: {len(rows)}."]
    for i in numeric:
        values = columns[i]
        high, low = values.index(max(values)), values.index(min(values))
        out.append(f"Columna «{header[i].strip()}»: suma {sum(values)}; mayor {values[high]}{row_name(high)}; "
                   f"menor {values[low]}{row_name(low)}.")
    return "\n".join(out)


# ---------- Markdown a bloques ----------

def unfence(markdown):
    """Si toda la respuesta viene envuelta en ``` (pasa a menudo con documentos), se quita el envoltorio."""
    found = re.fullmatch(r"\s*```(?:markdown|md)?[ \t]*\n(.*?)\n```\s*", markdown, re.DOTALL)
    return found.group(1) if found else markdown.strip()


def blocks(markdown):
    """Los bloques del texto: `("heading", nivel, texto)`, `("bullet"|"number", nivel, texto, lista)`,
    `("para", líneas)`, `("code", líneas)` y `("table", filas)`."""
    out, para, lines = [], [], unfence(markdown).split("\n")
    index, lists, numbering = 0, 0, False

    def flush():
        if para:
            out.append(("para", list(para)))
            para.clear()

    while index < len(lines):
        raw = lines[index]
        line = raw.strip()
        heading = re.match(r"(#{1,6})\s+(.*)", line)
        item = re.match(r"( *)([-*+]|\d{1,3}[.)])\s+(.*)", raw)
        if line.startswith("```"):
            flush()
            code = []
            index += 1
            while index < len(lines) and not lines[index].strip().startswith("```"):
                code.append(lines[index])
                index += 1
            out.append(("code", code))
        elif line.startswith("|") and line.endswith("|") and len(line) > 1:
            flush()
            rows = []
            while index < len(lines) and lines[index].strip().startswith("|"):
                cells = [c.strip() for c in lines[index].strip().strip("|").split("|")]
                if not all(re.fullmatch(r":?-+:?", c) for c in cells):  # la raya bajo la cabecera no es una fila
                    rows.append(cells)
                index += 1
            out.append(("table", rows))
            continue
        elif heading:
            flush()
            out.append(("heading", min(len(heading.group(1)), 3), heading.group(2).strip("# ")))
            numbering = False
        elif re.fullmatch(r"(?:-{3,}|\*{3,}|_{3,})", line):
            flush()
        elif item:
            flush()
            level = min(len(item.group(1)) // 2, 2)
            if item.group(2)[0].isdigit():
                if not numbering:
                    lists, numbering = lists + 1, True  # cada lista numerada empieza en 1
                out.append(("number", level, item.group(3), lists))
            else:
                out.append(("bullet", level, item.group(3), 0))
                numbering = numbering and level > 0  # una viñeta al margen cierra la lista numerada
        elif line:
            para.append(line)
            numbering = False
        else:
            flush()
        index += 1
    flush()
    return out


# ---------- Word ----------

_INLINE = re.compile(r"(\*\*.+?\*\*|__.+?__|`[^`]+`|(?<![\w*])\*[^*\s](?:[^*]*[^*\s])?\*(?![\w*]))")
_CONTROL = re.compile(r"[^\t\n\r\x20-퟿-�\U00010000-\U0010ffff]")
_W = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"'
_REL = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"


def _run(text, bold=False, italic=False, code=False):
    props = ("<w:b/>" if bold else "") + ("<w:i/>" if italic else "")
    if code:
        props = '<w:rFonts w:ascii="Consolas" w:hAnsi="Consolas" w:cs="Consolas"/>' + props
    props = f"<w:rPr>{props}</w:rPr>" if props else ""
    return f'<w:r>{props}<w:t xml:space="preserve">{escape(_CONTROL.sub("", text))}</w:t></w:r>'


def _runs(text, bold=False):
    text = re.sub(r"\[([^\]]+)\]\((https?://[^)]+)\)", r"\1 (\2)", text)  # enlaces: texto y dirección
    out = []
    for piece in filter(None, _INLINE.split(text)):
        if not _INLINE.fullmatch(piece):
            out.append(_run(piece, bold))
        elif piece.startswith("`"):
            out.append(_run(piece[1:-1], bold, code=True))
        elif piece.startswith(("**", "__")):
            out.append(_run(piece[2:-2], bold=True))
        else:
            out.append(_run(piece[1:-1], bold, italic=True))
    return "".join(out)


def _paragraph(content, style="", extra=""):
    props = (f'<w:pStyle w:val="{style}"/>' if style else "") + extra
    return f"<w:p>{f'<w:pPr>{props}</w:pPr>' if props else ''}{content}</w:p>"


def _table(rows):
    width = max(len(r) for r in rows)
    border = "".join(f'<w:{side} w:val="single" w:sz="4" w:color="999999"/>'
                     for side in ("top", "left", "bottom", "right", "insideH", "insideV"))
    out = [f'<w:tbl><w:tblPr><w:tblW w:w="5000" w:type="pct"/><w:tblBorders>{border}</w:tblBorders></w:tblPr>',
           "<w:tblGrid>" + "<w:gridCol/>" * width + "</w:tblGrid>"]
    for number, row in enumerate(rows):
        cells = (_paragraph(_runs(cell, bold=number == 0)) for cell in row + [""] * (width - len(row)))
        out.append("<w:tr>" + "".join(f"<w:tc>{c}</w:tc>" for c in cells) + "</w:tr>")
    return "".join(out) + "</w:tbl>" + _paragraph("")


def _body(parsed):
    out = []
    for block in parsed:
        kind = block[0]
        if kind == "heading":
            out.append(_paragraph(_runs(block[2]), f"Heading{block[1]}"))
        elif kind in ("bullet", "number"):
            number = 1 if kind == "bullet" else block[3] + 1
            props = f'<w:numPr><w:ilvl w:val="{block[1]}"/><w:numId w:val="{number}"/></w:numPr>'
            out.append(_paragraph(_runs(block[2]), "ListParagraph", props))
        elif kind == "para":
            out.append(_paragraph("<w:r><w:br/></w:r>".join(_runs(line) for line in block[1])))
        elif kind == "code":
            out += [_paragraph(_run(line, code=True), "Code") for line in block[1]]
        elif block[1]:
            out.append(_table(block[1]))
    return "".join(out)


def _style(ident, name, size, bold=False, before=0, after=120, extra=""):
    weight = '<w:b/><w:color w:val="2E1A6B"/>' if bold else ""
    return (f'<w:style w:type="paragraph" w:styleId="{ident}"><w:name w:val="{name}"/>'
            f'{"" if ident == "Normal" else "<w:basedOn w:val=" + chr(34) + "Normal" + chr(34) + "/>"}'
            f'<w:qFormat/><w:pPr><w:spacing w:before="{before}" w:after="{after}"/>{extra}</w:pPr>'
            f'<w:rPr>{weight}<w:sz w:val="{size}"/></w:rPr></w:style>')


def _styles():
    normal = ('<w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:cs="Calibri"/>'
              '<w:lang w:val="es-MX"/></w:rPr></w:rPrDefault></w:docDefaults>')
    return (f'<w:styles {_W}>{normal}'
            + _style("Normal", "Normal", 22).replace('w:styleId="Normal"', 'w:default="1" w:styleId="Normal"')
            + _style("Heading1", "heading 1", 34, True, 0, 200, '<w:outlineLvl w:val="0"/>')
            + _style("Heading2", "heading 2", 28, True, 240, 120, '<w:outlineLvl w:val="1"/>')
            + _style("Heading3", "heading 3", 24, True, 160, 80, '<w:outlineLvl w:val="2"/>')
            + _style("ListParagraph", "List Paragraph", 22, after=60)
            + _style("Code", "Code", 19, after=0)
            + "</w:styles>")


def _numbering(lists):
    def levels(fmt, marks):
        return "".join(
            f'<w:lvl w:ilvl="{i}"><w:start w:val="1"/><w:numFmt w:val="{fmt}"/><w:lvlText w:val="{mark}"/>'
            f'<w:pPr><w:ind w:left="{720 * (i + 1)}" w:hanging="360"/></w:pPr></w:lvl>'
            for i, mark in enumerate(marks))

    out = [f'<w:numbering {_W}>',
           f'<w:abstractNum w:abstractNumId="0">{levels("bullet", ("•", "◦", "▪"))}</w:abstractNum>',
           f'<w:abstractNum w:abstractNumId="1">{levels("decimal", ("%1.", "%2.", "%3."))}</w:abstractNum>',
           '<w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num>']
    out += [f'<w:num w:numId="{n + 1}"><w:abstractNumId w:val="1"/>'
            '<w:lvlOverride w:ilvl="0"><w:startOverride w:val="1"/></w:lvlOverride></w:num>'
            for n in range(1, lists + 1)]
    return "".join(out) + "</w:numbering>"


def write_docx(path, markdown):
    parsed = blocks(markdown)
    lists = max((b[3] for b in parsed if b[0] == "number"), default=0)
    kind = "application/vnd.openxmlformats-officedocument.wordprocessingml"
    parts = {
        "[Content_Types].xml":
            '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
            '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
            '<Default Extension="xml" ContentType="application/xml"/>'
            f'<Override PartName="/word/document.xml" ContentType="{kind}.document.main+xml"/>'
            f'<Override PartName="/word/styles.xml" ContentType="{kind}.styles+xml"/>'
            f'<Override PartName="/word/numbering.xml" ContentType="{kind}.numbering+xml"/></Types>',
        "_rels/.rels":
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            f'<Relationship Id="rId1" Type="{_REL}/officeDocument" Target="word/document.xml"/></Relationships>',
        "word/_rels/document.xml.rels":
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            f'<Relationship Id="rId1" Type="{_REL}/styles" Target="styles.xml"/>'
            f'<Relationship Id="rId2" Type="{_REL}/numbering" Target="numbering.xml"/></Relationships>',
        "word/document.xml":
            f'<w:document {_W}><w:body>{_body(parsed)}<w:sectPr><w:pgSz w:w="12240" w:h="15840"/>'
            '<w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" w:header="708" w:footer="708" '
            'w:gutter="0"/></w:sectPr></w:body></w:document>',
        "word/styles.xml": _styles(),
        "word/numbering.xml": _numbering(lists),
    }
    with zipfile.ZipFile(path, "x", zipfile.ZIP_DEFLATED) as z:
        for name, xml in parts.items():
            z.writestr(name, '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n' + xml)


# ---------- guardar ----------

def title_of(markdown):
    """El nombre del documento: su primer título o, si no tiene, su primera línea."""
    text = unfence(markdown)
    found = re.search(r"^#{1,6}\s+(.+)$", text, re.MULTILINE)
    first = found.group(1) if found else next((line for line in text.split("\n") if line.strip()), "")
    name = re.sub(r"[*_`#]", "", first)
    name = re.sub(r'[<>:"/\\|?*\x00-\x1f]', " ", name)
    name = re.sub(r"\s+", " ", name).strip(" .")[:60].strip(" .")
    if not name or name.upper().split(".")[0] in {"CON", "PRN", "AUX", "NUL", "COM1", "LPT1"}:
        return "Documento"
    return name


def save_document(markdown, folder, kind="docx"):
    """Guarda en `folder` sin pisar nada («Nombre (2)»). Devuelve la ruta."""
    if kind not in KINDS:
        raise DocumentError(f"Formato no admitido: {kind}")
    if not markdown.strip():
        raise DocumentError("No hay nada que guardar.")
    try:
        os.makedirs(folder, exist_ok=True)
        base, number = title_of(markdown), 1
        while True:
            suffix = "" if number == 1 else f" ({number})"
            path = os.path.join(folder, f"{base}{suffix}.{kind}")
            try:
                if kind == "docx":
                    write_docx(path, markdown)
                else:
                    with open(path, "x", encoding="utf-8", newline="\n") as f:
                        f.write(unfence(markdown) + "\n")
                return path
            except FileExistsError:
                number += 1
    except OSError as error:
        raise DocumentError(f"No pude guardar el documento: {error.strerror or error}") from error
