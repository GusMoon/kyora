"""Las secciones de Kyora que se encienden y apagan (Configuración, nivel de arriba de la torre): a qué sección pertenece
cada acción, que apagada no se ejecuta, que se guarda en config.json y que el servicio del Server se detiene y vuelve."""
import json
import threading
import time
from types import SimpleNamespace

from kyora import config
from kyora.chat.service import ChatService
from kyora.chat.store import ChatStore
from kyora.core import sections
from kyora.core.actions import ActionRegistry


def test_every_action_belongs_to_its_section_and_the_rest_to_none():
    assert sections.section_of("music.download") == sections.section_of("music.panel") == "music"
    assert sections.section_of("page.toggle", {"name": "music"}) == "music"
    assert sections.section_of("page.toggle", {"name": "config"}) == ""
    assert sections.section_of("notes.list") == "notes"
    assert sections.section_of("search.open_mode", {"mode": "notes"}) == "notes"
    assert sections.section_of("files.roots") == "files"
    assert sections.section_of("chat.send") == sections.section_of("server.toggle") == "server"
    assert sections.section_of("search.open_mode", {"mode": "server"}) == "server"
    assert sections.section_of("claude.projects") == "chat"
    assert sections.section_of("chat.devices") == sections.section_of("chat.refresh") == ""  # la presencia no se apaga
    assert sections.section_of("wm.close") == sections.section_of("search.toggle") == ""


def test_what_is_not_known_counts_as_on():
    assert sections.is_on({}, "music") and sections.is_on(None, "notes") and not sections.is_on({"music": False}, "music")
    assert sections.normalized({"notes": False, "raro": False}) == {
        "music": True, "notes": False, "chat": True, "server": True, "files": True, "control": True}
    assert set(config.DEFAULTS["sections"]) == set(sections.SECTIONS) and all(config.DEFAULTS["sections"].values())


def test_an_action_of_an_off_section_is_refused_and_comes_back_when_it_is_on():
    state = {"notes": False}
    registry = ActionRegistry()
    registry.gate = lambda name, payload: (sections.section_of(name, payload)
                                           if state.get(sections.section_of(name, payload), True) is False else "")
    registry.register("notes.list", lambda: ["a"])
    registry.register("wm.close", lambda: "ok")
    refused = registry.invoke("notes.list")
    assert refused["ok"] is False and refused["error"]["code"] == "section_off" and "Notas" in refused["error"]["message"]
    assert registry.invoke("wm.close") == {"ok": True, "data": "ok"}  # lo demás sigue igual
    state["notes"] = True
    assert registry.invoke("notes.list") == {"ok": True, "data": ["a"]}


def test_the_choice_is_saved_without_touching_the_rest(tmp_path, monkeypatch):
    monkeypatch.setenv("APPDATA", str(tmp_path))
    config.load()
    saved = {**sections.normalized({}), "music": False}
    config.save_option("sections", saved)
    data = json.loads((tmp_path / "Kyora" / "config.json").read_text(encoding="utf-8"))
    assert data["sections"]["music"] is False and data["config_version"] == config.CONFIG_VERSION
    assert config.load()["sections"]["music"] is False


def wait_for(condition):
    for _ in range(200):
        if condition():
            return True
        time.sleep(0.01)
    return False


def test_the_server_service_pauses_and_resumes(tmp_path):
    """Con la sección apagada el servicio no abre sesión (dice «paused»); encendida, vuelve a intentarlo."""
    events = []
    env = SimpleNamespace(ready=False, missing=lambda: ["CHAT_EMAIL"], device="pc")
    service = ChatService(tmp_path / "datos", events.append, config=dict, env_loader=lambda: env,
                          store=ChatStore(":memory:"))
    thread = threading.Thread(target=service._sync_loop, daemon=True)
    thread.start()
    assert wait_for(lambda: service.state == "unconfigured")
    service.pause()
    assert wait_for(lambda: service.state == "paused") and not service._ready.is_set()
    assert any(e.get("state") == "paused" for e in events if e.get("kind") == "connection")
    service.resume()
    assert wait_for(lambda: service.state == "unconfigured") and not service._paused.is_set()
    service.stop()
    thread.join(2)
    assert not thread.is_alive()
