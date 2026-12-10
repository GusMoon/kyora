"""Poner y quitar los hooks de Kyora en el settings.json de Claude Code sin tocar lo demás."""
import json

from kyora.chat import hooks_setup

TOOLS = "C:/repos/kyora/Platform/Desktop/tools"
PYTHON = "C:/repos/kyora/Platform/Desktop/.venv/Scripts/pythonw.exe"
OTHER = {"type": "command", "command": "otra-cosa.exe", "args": ["--hace-algo"], "timeout": 5}


def events(settings):
    return settings.get("hooks", {})


def scripts(group_list):
    return [h["args"][0].rsplit("/", 1)[-1] for g in group_list for h in g["hooks"]]


def test_all_events_are_installed_with_long_timeouts_only_where_waiting():
    settings = hooks_setup.apply({}, TOOLS, PYTHON)
    hooks = events(settings)
    assert set(hooks) == {"Stop", "Notification", "PermissionRequest", "SessionStart", "UserPromptSubmit", "SessionEnd"}
    assert scripts(hooks["Stop"]) == ["aviso_claude.py", "puente_claude.py"]
    assert hooks["Notification"][0]["matcher"] == "permission_prompt"
    stop_wait = hooks["Stop"][1]["hooks"][0]["timeout"]
    assert stop_wait > hooks_setup.WAIT_PROMPT and hooks["Stop"][0]["hooks"][0]["timeout"] == 15   # el aviso no espera
    assert hooks["PermissionRequest"][0]["hooks"][0]["timeout"] > hooks_setup.WAIT_PERMISSION
    assert hooks["UserPromptSubmit"][0]["hooks"][0]["timeout"] == 15                              # el estado no espera


def test_notices_only_leaves_the_bridge_out():
    hooks = events(hooks_setup.apply({}, TOOLS, PYTHON, bridge=False))
    assert set(hooks) == {"Stop", "Notification"} and scripts(hooks["Stop"]) == ["aviso_claude.py"]


def test_repeating_it_changes_nothing_and_other_hooks_and_settings_survive():
    start = {"model": "sonnet", "hooks": {"Stop": [{"hooks": [OTHER]}], "PostToolUse": [{"hooks": [OTHER]}]}, "extra": {"a": 1}}
    once = hooks_setup.apply(json.loads(json.dumps(start)), TOOLS, PYTHON)
    twice = hooks_setup.apply(json.loads(json.dumps(once)), TOOLS, PYTHON)
    assert once == twice
    assert once["model"] == "sonnet" and once["extra"] == {"a": 1}
    assert OTHER in [h for g in once["hooks"]["Stop"] for h in g["hooks"]] and "PostToolUse" in once["hooks"]
    assert scripts(once["hooks"]["Stop"]).count("puente_claude.py") == 1


def test_an_old_path_of_kyora_is_replaced_not_duplicated():
    old = {"hooks": {"Stop": [{"hooks": [{"type": "command", "command": "C:/viejo/Platform/Kyora/.venv/Scripts/pythonw.exe",
                                          "args": ["C:/viejo/Platform/Kyora/tools/aviso_claude.py"], "timeout": 15}]}]}}
    new = hooks_setup.apply(old, TOOLS, PYTHON)
    commands = [h["args"][0] for g in new["hooks"]["Stop"] for h in g["hooks"]]
    assert not any("Platform/Kyora" in c for c in commands) and commands.count(f"{TOOLS}/aviso_claude.py") == 1


def test_removing_takes_only_kyoras_and_leaves_the_rest():
    settings = hooks_setup.apply({"hooks": {"Stop": [{"hooks": [OTHER]}]}}, TOOLS, PYTHON)
    assert hooks_setup.strip(settings) == 7
    assert settings == {"hooks": {"Stop": [{"hooks": [OTHER]}]}}
    assert hooks_setup.strip(hooks_setup.apply({}, TOOLS, PYTHON)) == 7 and hooks_setup.strip({}) == 0


def test_run_writes_a_backup_and_does_not_rewrite_when_nothing_changes(tmp_path):
    path = tmp_path / "settings.json"
    path.write_text(json.dumps({"model": "sonnet"}), encoding="utf-8")
    out = []
    assert hooks_setup.run(path, TOOLS, PYTHON, out=out.append) == 0
    backups = list(tmp_path.glob("settings.json.bak-*"))
    assert len(backups) == 1 and json.loads(backups[0].read_text(encoding="utf-8")) == {"model": "sonnet"}
    assert "PermissionRequest" in json.loads(path.read_text(encoding="utf-8"))["hooks"]
    out.clear()
    assert hooks_setup.run(path, TOOLS, PYTHON, out=out.append) == 0
    assert "no se cambió nada" in out[0] and len(list(tmp_path.glob("settings.json.bak-*"))) == 1
    assert hooks_setup.run(path, TOOLS, PYTHON, mode="quitar", out=out.append) == 0
    assert "hooks" not in json.loads(path.read_text(encoding="utf-8"))


def test_view_writes_nothing_and_a_broken_file_is_not_overwritten(tmp_path):
    path = tmp_path / "settings.json"
    assert hooks_setup.run(path, TOOLS, PYTHON, mode="ver", out=lambda t: None) == 0 and not path.exists()
    path.write_text("{ esto no es json", encoding="utf-8")
    assert hooks_setup.run(path, TOOLS, PYTHON, out=lambda t: None) == 1
    assert path.read_text(encoding="utf-8") == "{ esto no es json"
