"""El Control del móvil: un WebSocket en la red local para manejar esta PC (escribir, volumen, brillo, ventanas, apps).

- Escucha en todas las interfaces, puerto 47821 (o `control_port` de config.json). La primera vez Windows pregunta si
  Python puede usar la red: hay que permitir «Redes privadas».
- El móvil sabe dónde está la PC porque el latido de Supabase lleva `lan = {host, port, key}` (ver ChatService._beat):
  solo tu cuenta de administrador lo puede leer.
- Al conectarse, la PC manda un reto (`hello {nonce}`) y el móvil contesta `auth {mac}` con HMAC-SHA256(clave, reto):
  la clave nunca viaja por la red. Lo que se escribe sí va sin cifrar dentro de la red local.
- Un solo móvil a la vez: uno nuevo desplaza al anterior.
- Mientras hay un móvil conectado, cada poco se mira si cambiaron las ventanas, el volumen o lo que hay en la ventana de
  delante (el contexto) y se le mandan.
"""
import hashlib
import hmac
import json
import logging
import secrets
import socket
import threading

from kyora.control import protocol

log = logging.getLogger("kyora.control")

DEFAULT_PORT = 47821
AUTH_TIMEOUT = 5.0
PUSH_EVERY = 0.7
VERSION = 1
KEY_FILE = "control.key"


def load_key(folder):
    """La clave del Control (se crea la primera vez y se guarda en %APPDATA%\\Kyora\\control.key)."""
    path = folder / KEY_FILE
    try:
        key = path.read_text(encoding="utf-8").strip()
        if len(key) >= 32:
            return key
    except OSError:
        pass
    key = secrets.token_hex(16)
    try:
        path.write_text(key, encoding="utf-8")
    except OSError as err:
        log.warning("Control: no pude guardar la clave (%s); valdrá solo hasta cerrar Kyora", err)
    return key


def signature(key, nonce):
    return hmac.new(key.encode("utf-8"), nonce.encode("utf-8"), hashlib.sha256).hexdigest()


def local_ip():
    """La IP de esta PC en la red local (la de la interfaz que sale a Internet). Sin red, None."""
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
            probe.connect(("192.0.2.1", 9))  # no se manda nada: solo elige la interfaz
            ip = probe.getsockname()[0]
    except OSError:
        return None
    return None if ip.startswith("127.") or ip == "0.0.0.0" else ip


class ControlServer:
    def __init__(self, source, key, port=DEFAULT_PORT, host="0.0.0.0", ip=local_ip, push_every=PUSH_EVERY):
        self.source = source
        self.key = key
        self.port = port
        self.host = host
        self._ip = ip
        self._push_every = push_every
        self._server = None
        self._client = None  # (conexión, lock de envío) del móvil autenticado
        self._client_lock = threading.Lock()
        self._sent = {}
        self._stop = threading.Event()
        self.running = False

    # ---------- arrancar y parar ----------

    def start(self):
        from websockets.sync.server import serve

        self._stop.clear()  # (se puede volver a encender tras `stop`)

        try:
            self._server = serve(self._handle, self.host, self.port, compression=None, max_size=65536,
                                 ping_interval=10, ping_timeout=10, logger=logging.getLogger("kyora.control.ws"))
        except OSError as err:
            log.warning("Control: no pude escuchar en el puerto %s (%s); el Control del móvil no funcionará", self.port, err)
            return False
        if self.port == 0:
            self.port = self._server.socket.getsockname()[1]
        self.running = True
        threading.Thread(target=self._server.serve_forever, daemon=True, name="kyora-control").start()
        threading.Thread(target=self._push_loop, daemon=True, name="kyora-control-push").start()
        log.info("Control: escuchando en el puerto %s", self.port)
        return True

    def stop(self):
        self._stop.set()
        self.running = False
        if self._server is not None:
            try:
                self._server.shutdown()
            except Exception:
                log.debug("Control: fallo al parar", exc_info=True)

    def lan_info(self):
        """Lo que va en el latido para que el móvil encuentre esta PC; None si no está escuchando o no hay red."""
        if not self.running:
            return None
        ip = self._ip()
        return {"host": ip, "port": self.port, "key": self.key, "v": VERSION} if ip else None

    @property
    def connected(self):
        return self._client is not None

    # ---------- un móvil ----------

    def _handle(self, conn):
        nonce = secrets.token_hex(16)
        try:
            conn.send(json.dumps({"t": "hello", "nonce": nonce, "v": VERSION}))
            first = json.loads(conn.recv(timeout=AUTH_TIMEOUT))
        except (TimeoutError, ValueError):
            conn.close(4001, "sin autenticar")
            return
        except Exception:
            log.debug("Control: conexión cortada antes de autenticar", exc_info=True)
            return
        if not isinstance(first, dict) or first.get("t") != "auth" or not hmac.compare_digest(
                str(first.get("mac", "")), signature(self.key, nonce)):
            log.warning("Control: conexión rechazada desde %s (clave incorrecta)", _peer(conn))
            conn.close(4003, "clave incorrecta")
            return
        lock = threading.Lock()
        with self._client_lock:
            old, self._client = self._client, (conn, lock)
            self._sent = {}
        if old is not None:
            old[0].close(4000, "otro móvil")
        log.info("Control: móvil conectado desde %s", _peer(conn))
        self._send(conn, lock, {"t": "ready"})
        self._push(force=True)
        try:
            for raw in conn:
                try:
                    message = json.loads(raw)
                except ValueError:
                    message = None
                for reply in protocol.handle(self.source, message):
                    self._remember(reply)
                    self._send(conn, lock, reply)
        except Exception:
            log.debug("Control: conexión terminada", exc_info=True)
        finally:
            with self._client_lock:
                if self._client is not None and self._client[0] is conn:
                    self._client = None
            log.info("Control: móvil desconectado")

    def _send(self, conn, lock, message):
        try:
            with lock:
                conn.send(json.dumps(message, ensure_ascii=False))
        except Exception:
            log.debug("Control: no se pudo enviar", exc_info=True)

    def _remember(self, reply):
        if reply.get("t") in ("windows", "state", "context"):
            self._sent[reply["t"]] = reply

    # ---------- lo que cambia en la PC ----------

    def _push(self, force=False):
        client = self._client
        if client is None:
            return
        for build in (protocol.state_of, protocol.windows_of, protocol.context_of):
            try:
                reply = build(self.source)
            except Exception:
                log.debug("Control: no pude leer el estado", exc_info=True)
                continue
            if reply is None or (not force and self._sent.get(reply["t"]) == reply):
                continue
            self._remember(reply)
            self._send(*client, reply)

    def _push_loop(self):
        while not self._stop.wait(self._push_every):
            self._push()


def _peer(conn):
    try:
        return conn.remote_address[0]
    except (AttributeError, IndexError, TypeError, OSError):
        return "?"
