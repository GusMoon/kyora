"""Lanzar los .bat de docs/scripts/kyora/ y volver a abrir Kyora, desde el menú de la lechuza.

Solo se pueden lanzar los scripts de esta lista cerrada (nunca una ruta que llegue de fuera).
"""
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[4]  # la raíz del repositorio (la que tiene platform/, scripts/ y server/)
CODE = ROOT / "platform" / "desktop"
CREATE_NO_WINDOW = 0x08000000
DETACHED_PROCESS = 0x00000008
CREATE_NEW_PROCESS_GROUP = 0x00000200

# nombre -> (archivo .bat, argumentos, cerrar Kyora antes de lanzarlo)
SCRIPTS = {
    "actualizar": ("actualizarKyora.bat", [], False),  # el .bat ya cierra Kyora él solo
    "instalar_inicio": ("instalarInicio.bat", [], False),
}


# lo de Windows que abre el escritorio: el Administrador de tareas, Equipos en el Explorador y las Fotos
PARTS = {"tasks": ("taskmgr.exe", ""), "drives": ("explorer.exe", "shell:MyComputerFolder"), "photos": ("ms-photos:", "")}


def open_part(key):
    """Abre una parte de Windows de la lista cerrada `PARTS`."""
    if key not in PARTS:
        raise ValueError(f"No existe {key}")
    target, arguments = PARTS[key]
    os.startfile(target, arguments=arguments)


def script_command(name, root=ROOT):
    """Orden para abrir el script `name` en una consola nueva. ValueError si no está en la lista."""
    if name not in SCRIPTS:
        raise ValueError(f"No existe el script {name}")
    bat, args, _ = SCRIPTS[name]
    return ["cmd", "/c", "start", "", str(Path(root) / "docs" / "scripts" / "kyora" / bat), *args]


def closes_kyora(name):
    return SCRIPTS[name][2]


def run_script(name):
    subprocess.Popen(script_command(name), cwd=str(ROOT), creationflags=CREATE_NO_WINDOW)


def relaunch():
    """Abre otra Kyora que espera a que esta se cierre (--restart) y arranca sin consola."""
    exe = Path(sys.executable)
    windowless = exe.with_name("pythonw.exe")
    subprocess.Popen(
        [str(windowless if windowless.exists() else exe), "-m", "kyora", "--restart"],
        cwd=str(CODE), creationflags=DETACHED_PROCESS | CREATE_NEW_PROCESS_GROUP, close_fds=True,
    )
