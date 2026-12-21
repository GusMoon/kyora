"""Uso del equipo para el Lobby: CPU, RAM, disco y batería (psutil; solo lectura y barato)."""
import platform
import time
from collections import deque

import psutil

DISK = "C:\\"
HISTORY = 60  # valores guardados de CPU y RAM (uno por lectura: 2 minutos con una lectura cada 2 s)


def usage(disk=True):
    """{cpu, ram, ram_used, ram_total} y, si `disk`, también {disk, disk_used, disk_total}. Porcentajes enteros."""
    memory = psutil.virtual_memory()
    data = {
        "cpu": round(psutil.cpu_percent(None)),  # desde la llamada anterior: no bloquea
        "ram": round(memory.percent), "ram_used": memory.used, "ram_total": memory.total,
    }
    data.update(host=platform.node(), uptime=max(time.time() - psutil.boot_time(), 0) // 60 * 60, processes=len(psutil.pids()))
    battery = psutil.sensors_battery()
    if battery is not None:
        data.update(battery=round(battery.percent), plugged=bool(battery.power_plugged))
    if disk:
        try:
            d = psutil.disk_usage(DISK)
            data.update(disk=round(d.percent), disk_used=d.used, disk_total=d.total)
        except OSError:
            pass
    return data


class NetRate:
    """Lo que baja y sube la red ahora mismo, en bytes por segundo: la diferencia entre dos lecturas."""

    def __init__(self, counters=psutil.net_io_counters, clock=time.monotonic):
        self._counters, self._clock = counters, clock
        self._last = None  # (segundo, bajados, subidos)

    def read(self):
        """{down, up}, o {} en la primera lectura (aún no hay con qué comparar) o sin red."""
        io = self._counters()
        if io is None:
            self._last = None
            return {}
        now, last = self._clock(), self._last
        self._last = (now, io.bytes_recv, io.bytes_sent)
        if last is None or now <= last[0]:
            return {}
        passed = now - last[0]  # al reiniciarse un adaptador la cuenta baja: eso no es tráfico
        return {"down": round(max(io.bytes_recv - last[1], 0) / passed), "up": round(max(io.bytes_sent - last[2], 0) / passed)}


class History:
    """Los últimos valores de CPU y RAM, para la gráfica de rendimiento."""

    def __init__(self, size=HISTORY):
        self.cpu, self.ram = deque(maxlen=size), deque(maxlen=size)

    def add(self, data):
        if "cpu" in data:
            self.cpu.append(data["cpu"])
            self.ram.append(data["ram"])

    def as_dict(self):
        return {"cpu": list(self.cpu), "ram": list(self.ram)}


def gigabytes(n):
    """Bytes -> texto en GB con coma decimal, como se escribe en español."""
    return f"{n / 1024 ** 3:.1f}".replace(".", ",")
