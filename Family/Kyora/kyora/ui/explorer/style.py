"""Hoja de estilos de los paneles: los tokens del tema sobre los widgets de Qt, con la rúbrica de Docs/DISEÑO.md
(planos, rectos, líneas de 1 px y el acento para lo activo)."""
from PySide6.QtGui import QColor

from kyora.ui.hud import css as _css  # el nombre con el que la usan el chat y las notas


def _lighter(color, factor=118):
    return QColor(color).lighter(factor).name()


def box(t, background=None):
    """Una superficie con su borde de 1 px (campos y botones)."""
    return f"background: {_css(background or t.field)}; border: 1px solid {_css(t.line)}; border-radius: 0px;"


def flat(t):
    """Lo propio de tareas y notas: el título y el cuerpo de lo que se está escribiendo."""
    return (
        # la tarea abierta: letra más contenida (Gustavo la quería menos grande; nunca por debajo de 15 px)
        f"QLineEdit#Title {{ font: 600 {t.font_px}px '{t.font_family}'; }}"
        f"QPlainTextEdit#Body {{ font: {t.font_px}px '{t.font_family}'; }}"
    )


def stylesheet(t, flat_style=False):
    """La hoja de los paneles; `flat_style`: añade lo de tareas y notas (ver `flat`)."""
    f = f"{t.font_px}px '{t.font_family}'"
    return _base(t, f) + (flat(t) if flat_style else "")


def _base(t, f):
    return (
        f"QWidget {{ color: {t.ink}; font: {f}; }}"
        f"#ExplorerBody, #ExplorerBody QWidget#Plain {{ background: transparent; }}"
        f"QListView, QTreeView, QListWidget, QPlainTextEdit, QTextBrowser, QScrollArea {{"
        f" background: transparent; border: 0; outline: 0; }}"
        f"QListView::item, QTreeView::item, QListWidget::item {{ border-radius: 0px; padding: 3px; }}"
        f"QListView::item:hover, QTreeView::item:hover, QListWidget::item:hover {{ background: {_css(t.hover)}; }}"
        f"QListView::item:selected, QTreeView::item:selected, QListWidget::item:selected {{"
        f" background: {t.plate_pick}; color: {t.ink}; border: 1px solid {_css(t.gold_line)}; }}"
        f"QTreeView::branch:selected, QTreeView::branch:hover {{ background: transparent; }}"
        f"QListView::indicator {{ width: 14px; height: 14px; border: 1px solid {_css(t.edge_strong)};"
        f" background: {_css(t.field)}; }}"
        f"QListView::indicator:checked {{ background: {t.gold}; border-color: {t.gold}; }}"
        f"QHeaderView::section {{ background: transparent; color: {t.dim}; border: 0;"
        f" border-bottom: 1px solid {_css(t.line)}; padding: 4px 8px; }}"
        f"#Sidebar, #Preview {{ background: {_css(t.field)}; border: 1px solid {_css(t.line)}; }}"
        f"#Crumb {{ background: transparent; border: 0; padding: 4px 8px; }}"
        f"#Crumb:hover {{ background: {_css(t.hover)}; }}"
        f"#Crumb[last=\"true\"] {{ font-weight: bold; }}"
        f"#PathBox {{ background: transparent; border: 0; }}"
        # controles: planos y rectos; el borde se enciende con el ratón y con el foco
        f"QLineEdit {{ {box(t)} padding: 6px 12px; selection-background-color: {_css(t.gold_soft)}; }}"
        f"QLineEdit:focus {{ border-color: {_css(t.gold_line)}; }}"
        f"QPushButton {{ {box(t)} padding: 6px 14px; }}"
        f"QPushButton:hover {{ border-color: {_css(t.edge_strong)}; background: {t.plate_pick}; }}"
        f"QPushButton:pressed {{ background: {_css(t.gold_soft)}; border-color: {_css(t.gold_line)}; }}"
        f"QPushButton#Accent {{ color: {t.on_accent}; font-weight: bold; background: {t.gold};"
        f" border-color: {t.gold}; }}"
        f"QPushButton#Accent:hover {{ background: {_lighter(t.gold, 110)}; }}"
        f"QCheckBox {{ spacing: 8px; }}"
        f"QProgressBar {{ background: {_css(t.line)}; border: 0; max-height: 8px; }}"
        f"QProgressBar::chunk {{ background: {t.gold}; width: 6px; margin-right: 2px; }}"
        f"QSlider::groove:horizontal {{ height: 4px; background: {_css(t.line)}; }}"
        f"QSlider::sub-page:horizontal {{ background: {t.gold}; }}"
        f"QSlider::handle:horizontal {{ width: 8px; margin: -6px 0; background: {t.ink}; }}"
        f"QScrollBar:vertical {{ background: transparent; width: 8px; }}"
        f"QScrollBar:horizontal {{ background: transparent; height: 8px; }}"
        f"QScrollBar::handle {{ background: {_css(t.edge_strong)}; min-height: 30px; min-width: 30px; }}"
        f"QScrollBar::handle:hover {{ background: {_css(t.gold_line)}; }}"
        f"QScrollBar::add-line, QScrollBar::sub-line {{ width: 0; height: 0; }}"
        f"QScrollBar::add-page, QScrollBar::sub-page {{ background: transparent; }}"
        f"QSplitter::handle {{ background: transparent; width: 8px; }}"
        f"#Dialog {{ background: {t.frame}; border: 1px solid {_css(t.gold_line)}; }}"
        f"#Dim {{ color: {t.dim}; }}"
        f"#Chip {{ color: {t.accent_text}; border: 1px solid {_css(t.gold_line)}; background: {_css(t.gold_soft)};"
        f" padding: 3px 10px; }}"
        # ---------- panel de arriba: tarjetas, números y migas de pan ----------
        f"#CardTitle, #Heading, #PageTitle, #DateLine, #Big {{ font: 600 {t.font_px}px '{t.font_family}';"
        f" color: {t.ink}; }}"
        f"#BigNumber, #MidNumber, #SectionNumber, #Clock {{ font: {t.font_px}px '{t.font_family}'; color: {t.ink}; }}"
        f"#Pill {{ {box(t)} padding: 5px 14px; }}"
        f"#Pill:hover {{ background: {t.plate_pick}; }}"
        f"#Pill:checked {{ background: {_css(t.gold_soft)}; border-color: {_css(t.gold_line)};"
        f" color: {t.accent_text}; font-weight: bold; }}"
        f"#ClockSuffix {{ font: {t.font_px}px '{t.font_family}'; color: {t.dim}; }}"
        # panel de la tarea: sin cajas (como la referencia), el texto es el contenido
        f"QLineEdit#Title {{ background: transparent; border: 0; padding: 2px 0; font: 600 {t.font_px}px '{t.font_family}'; }}"
        f"QLineEdit#Bare {{ background: transparent; border: 0; padding: 4px 0; color: {t.dim}; }}"
        f"QLineEdit#Bare:focus {{ color: {t.ink}; }}"
        f"QPlainTextEdit#Body {{ background: transparent; border: 0; font: {t.font_px}px '{t.font_family}'; color: {t.ink}; }}"
        f"QListWidget#Checklist::item {{ padding: 5px 2px; border: 0; border-bottom: 1px solid {_css(t.line)}; }}"
        f"#Ghost {{ background: transparent; border: 0; padding: 4px 8px; color: {t.dim}; }}"
        f"#Ghost:hover {{ background: {_css(t.hover)}; color: {t.ink}; }}"
        f"QTextEdit, QPlainTextEdit#Source {{ background: transparent; border: 0; }}"
        f"QPlainTextEdit#Field, QDateTimeEdit {{ {box(t)} padding: 4px 8px; }}"
        f"QPlainTextEdit#Field:focus {{ border-color: {_css(t.gold_line)}; }}"
        f"QDateTimeEdit::up-button, QDateTimeEdit::down-button {{ width: 0; border: 0; }}"
        f"#CrumbRoot {{ font: {t.font_px}px '{t.font_family}'; color: {t.dim}; }}"
        f"#CrumbLeaf {{ font: bold {t.font_px}px '{t.font_family}'; color: {t.ink}; }}"
        f"#Crumb {{ font: {t.font_px}px '{t.font_family}'; color: {t.dim}; }}"
        f"#Crumb[last=\"true\"] {{ color: {t.ink}; }}"
        f"#Divider {{ background: {_css(t.line)}; border: 0; }}"
    )
