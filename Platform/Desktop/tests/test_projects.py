"""Los proyectos de la PC para CLAUDE en el móvil: catálogo con sus chats, elegir carpeta, crear proyecto y órdenes."""
import json
import os

import pytest

from kyora.chat import projects


def write_chat(home, folder, session, lines, mtime):
    where = projects.claude_projects(home) / projects.encoded(folder)
    where.mkdir(parents=True, exist_ok=True)
    path = where / f"{session}.jsonl"
    path.write_text("\n".join(json.dumps(line) for line in lines), encoding="utf-8")
    os.utime(path, (mtime, mtime))
    return path


def user(text, **extra):
    return {"type": "user", "message": {"role": "user", "content": text}, **extra}


def test_the_encoded_name_matches_claude_code():
    assert projects.encoded("C:\\repositories\\kyora") == "C--repositories-kyora"


def test_a_chat_title_is_the_first_real_user_message(tmp_path):
    path = write_chat(tmp_path, "C:/x", "a", [
        {"type": "summary", "summary": "algo"},
        user("<command-name>/clear</command-name>"),
        user("ignorar", isMeta=True),
        user([{"type": "text", "text": "[Desde el móvil] Arregla   el login\npor favor"}]),
    ], 1000)
    assert projects.chat_title(path, phone_prefix="[Desde el móvil] ") == "Arregla el login por favor"


def test_the_opened_projects_with_their_chats_newest_first_without_repeats(tmp_path):
    web, api = tmp_path / "web", tmp_path / "api"
    web.mkdir()
    api.mkdir()
    home = tmp_path / "home"
    for folder in (web, api):
        os.utime(folder, (100, 100))
    write_chat(home, api, "old", [user("primero")], 2000)
    write_chat(home, api, "new", [user("segundo")], 3000)
    found = projects.Catalog(home=home).projects([str(web), str(api), str(api) + "\\", str(tmp_path / "nada")])
    assert [p["name"] for p in found] == ["api", "web", "nada"]
    assert [c["id"] for c in found[0]["chats"]] == ["new", "old"]
    assert found[0]["chats"][0]["title"] == "segundo"
    assert found[1]["chats"] == []
    assert found[2]["missing"] is True


def test_the_chat_folder_is_matched_without_caring_about_case(tmp_path):
    home = tmp_path / "home"
    folder = tmp_path / "Repo"
    folder.mkdir()
    where = projects.claude_projects(home) / projects.encoded(str(folder)).lower()
    where.mkdir(parents=True)
    (where / "s1.jsonl").write_text(json.dumps(user("hola")), encoding="utf-8")
    assert [c["id"] for c in projects.Catalog(home=home).chats(folder)] == ["s1"]


def test_browse_lists_drives_then_folders_and_files_only_when_asked(tmp_path):
    (tmp_path / "b").mkdir()
    (tmp_path / "A").mkdir()
    (tmp_path / "file.txt").write_text("x")
    drives = projects.browse("", list_drives=lambda: ["C:\\", "D:\\"])
    assert drives["dirs"] == [{"name": "C:", "path": "C:\\"}, {"name": "D:", "path": "D:\\"}]
    seen = projects.browse(str(tmp_path))
    assert [d["name"] for d in seen["dirs"]] == ["A", "b"]
    assert seen["files"] == []
    assert seen["parent"] == str(tmp_path.parent)
    assert [f["name"] for f in projects.browse(str(tmp_path), files=True)["files"]] == ["file.txt"]
    with pytest.raises(projects.ProjectError):
        projects.browse(str(tmp_path / "nada"))


def test_opening_a_folder_inside_a_repository_opens_the_repository(tmp_path):
    repo = tmp_path / "kyora"
    (repo / ".git").mkdir(parents=True)
    (repo / "Platform" / "Mobile").mkdir(parents=True)
    assert projects.open_project(str(repo / "Platform" / "Mobile")) == {"name": "kyora", "path": str(repo)}
    with pytest.raises(projects.ProjectError):
        projects.open_project(str(tmp_path / "nada"))


def test_a_new_project_is_a_new_folder_with_a_valid_name(tmp_path):
    made = projects.new_project(str(tmp_path), "  Mi   app ")
    assert made["name"] == "Mi app" and (tmp_path / "Mi app").is_dir()
    for bad in ("", "a/b", "c:d", ".."):
        with pytest.raises(projects.ProjectError):
            projects.new_project(str(tmp_path), bad)
    with pytest.raises(projects.ProjectError):
        projects.new_project(str(tmp_path), "Mi app")
    with pytest.raises(projects.ProjectError):
        projects.new_project("", "otra")


class FakeServer:
    def __init__(self, opened=(), commands=()):
        self.opened = list(opened)
        self.commands = list(commands)
        self.finished = []
        self.catalogs = []

    def rpc(self, name, payload=None):
        if name == "claude_command_pending":
            pending, self.commands = self.commands, []
            return pending
        if name == "claude_command_finish":
            self.finished.append(payload)
            return None
        if name == "claude_projects_get":
            return self.opened
        if name == "claude_catalog_set":
            self.catalogs.append(payload)
            return None
        raise AssertionError(name)


class Clock:
    def __init__(self):
        self.now = 0.0

    def __call__(self):
        return self.now


def test_the_catalog_is_published_only_when_it_changes_or_is_asked_for(tmp_path):
    (tmp_path / "web").mkdir()
    server, clock = FakeServer(opened=[str(tmp_path / "web")]), Clock()
    mine = projects.Projects(server, catalog=projects.Catalog(home=tmp_path / "home"), clock=clock)
    mine.tick()
    assert [p["name"] for p in server.catalogs[0]["p_projects"]] == ["web"]
    clock.now = 61
    mine.tick()
    assert len(server.catalogs) == 1  # nada cambió
    server.commands = [{"id": "c1", "kind": "refresh", "payload": {}}]
    mine.tick()
    assert len(server.catalogs) == 2 and server.finished[0] == {"p_id": "c1", "p_ok": True, "p_result": {}}


def test_commands_browse_open_and_create_projects_and_report_errors(tmp_path):
    repo = tmp_path / "kyora"
    (repo / ".git").mkdir(parents=True)
    (repo / "Platform").mkdir()
    server = FakeServer(commands=[
        {"id": "c1", "kind": "browse", "payload": {"path": ""}},
        {"id": "c2", "kind": "open_project", "payload": {"path": str(repo / "Platform")}},
        {"id": "c3", "kind": "new_project", "payload": {"parent": str(tmp_path), "name": "nuevo"}},
        {"id": "c4", "kind": "new_project", "payload": {"parent": str(tmp_path), "name": "a/b"}},
    ])
    projects.Projects(server, catalog=projects.Catalog(home=tmp_path / "home"), list_drives=lambda: ["C:\\"]).tick()
    browse, opened, made, bad = server.finished
    assert browse["p_ok"] and browse["p_result"]["dirs"] == [{"name": "C:", "path": "C:\\"}]
    assert opened["p_result"] == {"name": "kyora", "path": str(repo)}
    assert made["p_ok"] and (tmp_path / "nuevo").is_dir()
    assert not bad["p_ok"] and bad["p_result"]["error"]


def test_chats_opened_in_a_subfolder_belong_to_the_project_not_to_the_subfolder(tmp_path):
    root = tmp_path / "repos"
    (root / "kyora" / "Platform" / "Mobile").mkdir(parents=True)
    (root / "kyora-web").mkdir()
    home = tmp_path / "home"
    mobile = root / "kyora" / "Platform" / "Mobile"
    write_chat(home, mobile, "m1", [{"type": "user", "cwd": str(mobile), "message": {"role": "user", "content": "desde Mobile"}}], 5000)
    write_chat(home, root / "kyora-web", "w1", [{"type": "user", "cwd": str(root / "kyora-web"), "message": {"content": "web"}}], 4000)
    found = {p["name"]: p for p in projects.Catalog(home=home).projects([str(root / "kyora"), str(root / "kyora-web")])}
    assert [c["id"] for c in found["kyora"]["chats"]] == ["m1"]
    assert found["kyora"]["chats"][0]["cwd"] == str(mobile)  # para reabrirlo hay que arrancar ahí
    assert [c["id"] for c in found["kyora-web"]["chats"]] == ["w1"]  # «kyora-web» no se cuela en «kyora»


def test_the_project_of_a_session_is_its_repository(tmp_path):
    repo = tmp_path / "kyora"
    (repo / ".git").mkdir(parents=True)
    (repo / "Platform" / "Desktop").mkdir(parents=True)
    assert projects.project_name(str(repo / "Platform" / "Desktop")) == "kyora"
    loose = tmp_path / "suelta"
    loose.mkdir()
    assert projects.project_name(str(loose)) == "suelta"
    assert projects.project_name("") == ""
