"""El chat y el mapa de la familia en la PC (kyora/family): los hilos, mandar sin duplicar, leídos, archivos, lo que se dice si
falta `hera.sql`, y los cuadros del mapa. Todo con un cliente falso: no se manda nada a nadie."""
import re
import urllib.error
from pathlib import Path

import pytest

from kyora.chat.client import ChatError
from kyora.core.actions import ActionError, ActionRegistry
from kyora.core.sections import section_of
from kyora.family import tiles
from kyora.family.service import MAX_FILE, NO_HERA, FamilyService, safe_name

ANA, LUIS = "11111111-1111-4111-8111-111111111111", "22222222-2222-4222-8222-222222222222"
ME = "99999999-9999-4999-8999-999999999999"


def note(ident, member=ANA, sender=ANA, body="hola", read=None):
    return {"id": ident, "member_id": member, "sender_id": sender, "body": body, "read_at": read, "created_at": "2026-12-21T10:00:00Z"}


class Client:
    """Supabase de mentira: guarda lo que se le manda."""
    user_id = ME

    def __init__(self):
        self.rows, self.places, self.uploads, self.calls = [], [], {}, []
        self.fail = {}  # {operación: ChatError}

    def _maybe(self, what):
        self.calls.append(what)
        if what in self.fail:
            raise self.fail[what]

    def rpc(self, name, args=None):
        self._maybe(name)
        if name == "hera_mark_read":
            for row in self.rows:
                if row["member_id"] == args["p_member"] and row["sender_id"] != ME:
                    row["read_at"] = "ahora"
            return None
        out = []
        for member, who in ((ANA, "Ana"), (LUIS, "Luis")):
            mine = [r for r in self.rows if r["member_id"] == member]
            out.append({"member_id": member, "username": who, "last": mine[-1] if mine else None,
                        "unread": sum(r["sender_id"] == member and not r["read_at"] for r in mine)})
        return out

    def select(self, table, query):
        self._maybe(f"select {table}")
        if table == "locations":
            return self.places
        ident = re.search(r"[?&]id=eq\.([\w-]+)", "?" + query)
        if ident:
            return [r for r in self.rows if r["id"] == ident[1]]
        member = re.search(r"member_id=eq\.([\w-]+)", query)[1]
        return [r for r in self.rows if r["member_id"] == member][::-1]

    def insert(self, table, row):
        self._maybe("insert")
        if any(r["id"] == row["id"] for r in self.rows):
            raise ChatError("23505", "duplicate key")
        row = {**row, "sender_id": ME, "read_at": None, "created_at": "2026-12-21T10:01:00Z"}
        self.rows.append(row)
        return row

    def upload(self, path, data, mime, bucket=None):
        self._maybe("upload")
        self.uploads[(bucket, path)] = (data, mime)

    def download(self, path, bucket=None):
        self._maybe("download")
        return b"foto"


def family(tmp_path, client=None, online=True):
    client, said = client or Client(), []
    service = FamilyService(tmp_path, lambda: client if online else None, said.append, spawn=lambda job: job())
    return service, client, said


def of(said, kind):
    return [event for event in said if event["kind"] == kind]


def test_it_brings_the_people_where_they_are_and_what_is_new(tmp_path):
    service, client, said = family(tmp_path)
    client.rows = [note("m1")]
    client.places = [{"user_id": ANA, "lat": 1.0, "lng": 2.0, "sharing": True}]
    service.sync()
    event = of(said, "threads")[0]
    assert [t["username"] for t in event["threads"]] == ["Ana", "Luis"] and event["locations"][ANA]["lat"] == 1.0
    assert event["error"] == "" and of(said, "incoming") == []  # lo que ya estaba al arrancar no avisa
    client.rows.append(note("m2", body="¿ya\nvienes?"))
    client.rows.append(note("m3", LUIS, ME, "voy"))  # lo mío (desde el móvil) tampoco
    service.sync()
    assert [(e["username"], e["text"]) for e in of(said, "incoming")] == [("Ana", "¿ya vienes?")]
    service.sync()
    assert len(of(said, "incoming")) == 1


def test_a_thread_is_read_only_when_the_panel_says_it_was_seen(tmp_path):
    service, client, said = family(tmp_path)
    client.rows = [note("m1"), note("m2", LUIS, LUIS)]
    service.open(ANA)
    event = of(said, "messages")[-1]
    assert [m["id"] for m in event["messages"]] == ["m1"] and event["unread"] and "hera_mark_read" not in client.calls
    service.read(ANA)
    service.sync()
    assert not of(said, "messages")[-1]["unread"] and client.rows[1]["read_at"] is None
    service.close()
    count = len(of(said, "messages"))
    service.sync()
    assert len(of(said, "messages")) == count  # cerrado, ya no se relee
    with pytest.raises(ValueError):
        service.open("x&select=*")  # solo un id de verdad llega a la dirección


def test_a_message_goes_once_even_if_the_answer_was_lost(tmp_path):
    service, client, said = family(tmp_path)
    client.fail["insert"] = ChatError("network", "Sin conexión con Supabase", retryable=True)
    sent = service.send(ANA, "  hola  ")
    assert sent["pending"] and sent["body"] == "hola" and of(said, "failed")[0]["id"] == sent["id"]
    client.fail.clear()
    client.rows.append({**note(sent["id"], sender=ME, body="hola")})  # sí había llegado: el reintento choca con él mismo
    service.retry(sent["id"])
    assert of(said, "sent")[0]["message"]["id"] == sent["id"] and len(client.rows) == 1
    service.retry(sent["id"])
    assert len(of(said, "sent")) == 1  # ya no queda nada que reintentar


def test_a_file_goes_to_the_family_bucket_and_the_limits_are_told_before(tmp_path):
    service, client, _said = family(tmp_path)
    photo = tmp_path / "mi foto ñ.png"
    photo.write_bytes(b"png")
    sent = service.send(ANA, path=str(photo))
    ((bucket, path), (data, mime)), = client.uploads.items()
    assert bucket == "hera-files" and path == f"{ANA}/{sent['id']}/mi foto _.png" and (data, mime) == (b"png", "image/png")
    assert client.rows[0]["file_name"] == "mi foto ñ.png" and client.rows[0]["size_bytes"] == 3
    with pytest.raises(ActionError):
        service.send(ANA, "   ")
    with pytest.raises(ActionError):
        service.send(ANA, path=str(tmp_path))
    big = tmp_path / "video.mp4"
    with open(big, "wb") as out:
        out.truncate(MAX_FILE + 1)
    with pytest.raises(ActionError) as err:
        service.send(ANA, path=str(big))
    assert "25 MB" in str(err.value) and len(client.rows) == 1


def test_a_file_is_downloaded_once_inside_its_folder(tmp_path):
    service, client, said = family(tmp_path)
    ident = "33333333-3333-4333-8333-333333333333"
    for _ in range(2):
        service.file(ident, f"{ANA}/x/foto.jpg", "../../foto.jpg")
    path = Path(of(said, "file")[-1]["path"])
    assert path.read_bytes() == b"foto" and path.parent == tmp_path / "family" / ident and client.calls.count("download") == 1
    client.fail["download"] = ChatError("404", "Object not found")
    service.file("44444444-4444-4444-8444-444444444444", "a/b.jpg", "b.jpg")
    assert of(said, "file_failed")[0]["error"] == "Object not found"


def test_without_hera_sql_or_connection_it_says_what_is_missing(tmp_path):
    service, client, said = family(tmp_path)
    client.fail["hera_threads"] = ChatError("PGRST202", "Could not find the function public.hera_threads")
    service.sync()
    assert of(said, "threads")[0]["threads"] is None and of(said, "threads")[0]["error"] == NO_HERA
    offline, _client, silent = family(tmp_path, online=False)
    offline.sync()
    assert silent == []
    with pytest.raises(ActionError):
        offline.open(ANA)
    offline.send(ANA, "hola")
    assert of(silent, "failed")


def test_its_actions_are_registered_and_belong_to_the_chat_section(tmp_path):
    service, *_ = family(tmp_path)
    registry = ActionRegistry()
    service.register(registry)
    for name in ("refresh", "open", "close", "read", "send", "retry", "file"):
        assert section_of(f"family.{name}", {}) == "chat"
    assert registry.invoke("family.send", {"member": ANA, "body": "x"})["ok"]


def test_names_are_safe_for_storage():
    assert safe_name("../a b?.png") == "archivo.._a b_.png" or "/" not in safe_name("../a b?.png")
    assert safe_name("") == "archivo"


# ---------- el mapa ----------

def test_the_projection_goes_and_comes_back():
    for lat, lng in ((0, 0), (20.97, -89.62), (-33.4, 151.2), (60.1, 24.9)):
        for zoom in (4, 12, 17):
            back = tiles.unproject(*tiles.project(lat, lng, zoom), zoom)
            assert back == pytest.approx((lat, lng), abs=1e-6)
    assert tiles.project(0, 0, 1) == pytest.approx((256, 256))
    assert tiles.meters_per_pixel(0, 0) == pytest.approx(156_543, rel=0.01)


def test_the_tiles_cover_the_window_without_gaps():
    for zoom, size in ((4, (800, 600)), (15, (1040, 900))):
        found = tiles.cover(20.97, -89.62, zoom, *size)
        lefts, tops = sorted({c[2] for c in found}), sorted({c[3] for c in found})
        assert lefts[0] <= 0 and tops[0] <= 0 and lefts[-1] + tiles.SIDE >= size[0] and tops[-1] + tiles.SIDE >= size[1]
        assert all(0 <= x < 2 ** zoom and 0 <= y < 2 ** zoom for x, y, *_ in found)


def test_everybody_fits_in_the_first_view():
    points = [(20.97, -89.62), (21.01, -89.58), (20.90, -89.70)]
    lat, lng, zoom = tiles.fit(points, 700, 700)
    cx, cy = tiles.project(lat, lng, zoom)
    for point in points:
        x, y = tiles.project(*point, zoom)
        assert abs(x - cx) < 350 and abs(y - cy) < 350
    assert tiles.fit([points[0]], 700, 700)[2] == 16 and tiles.fit([], 700, 700)[2] == 4


def test_a_tile_comes_from_the_disk_and_an_old_one_is_kept_without_network(tmp_path):
    asked, got, clock = [], [], {"now": 0.0}

    def fetch(url):
        asked.append(url)
        if len(asked) > 1:
            raise urllib.error.URLError("sin red")
        return b"png"

    store = tiles.TileStore(tmp_path, lambda *tile: got.append(tile), fetch=fetch, clock=lambda: clock["now"])
    store.load(3, 1, 2)
    path = store.path(3, 1, 2)
    clock["now"] = path.stat().st_mtime + 60
    store.load(3, 1, 2)
    assert len(asked) == 1 and got == [(3, 1, 2, b"png")] * 2 and "/3/1/2.png" in asked[0]
    clock["now"] += 10 * tiles.FRESH_S
    store.load(3, 1, 2)  # caducado y sin red: mejor el viejo que nada
    assert len(asked) == 2 and got[-1] == (3, 1, 2, b"png")
    store.load(3, 9, 9)
    assert len(got) == 3
