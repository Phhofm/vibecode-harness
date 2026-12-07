"""Tests for the hook scripts — the deterministic enforcement layer."""
from __future__ import annotations

import os
import stat
import subprocess
from pathlib import Path

HOOKS = Path(__file__).resolve().parent.parent / "hooks"


def run_hook(script: str, *args: str, cwd: Path | None = None, env_extra: dict | None = None) -> subprocess.CompletedProcess:
    env = dict(os.environ)
    env.update(env_extra or {})
    return subprocess.run(
        ["sh", str(HOOKS / script), *args],
        cwd=str(cwd) if cwd else None,
        env=env, capture_output=True, text=True, check=False, timeout=30,
    )


def test_session_health_reports_installed_skill(tmp_path: Path):
    skill = tmp_path / ".kilo" / "skills" / "vibecode"
    skill.mkdir(parents=True)
    (skill / "SKILL.md").write_text("name: vibecode\nversion: 2.31\n", encoding="utf-8")
    result = run_hook("session-health.sh", "kilo", env_extra={"HOME": str(tmp_path)})
    assert result.returncode == 0
    assert "ok" in result.stdout
    assert "2.31" in result.stdout


def test_session_health_warns_on_missing_skill(tmp_path: Path):
    result = run_hook("session-health.sh", "kilo", env_extra={"HOME": str(tmp_path)})
    assert result.returncode == 0, "the probe must never block a session"
    out = result.stdout + result.stderr
    assert "WARN" in out
    assert "bootstrap.sh --update" in out


def test_session_health_warns_without_host():
    result = run_hook("session-health.sh")
    assert result.returncode == 0
    assert "WARN" in result.stdout


def _git_commit(repo: Path, msg: str) -> None:
    (repo / "f").write_text("x\n", encoding="utf-8")
    env = dict(os.environ, GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@t",
               GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@t")
    subprocess.run(["git", "-C", str(repo), "add", "."], check=True, timeout=30, env=env)
    subprocess.run(["git", "-C", str(repo), "commit", "-q", "-m", msg],
                   check=True, timeout=30, env=env)


def test_main_guard_blocks_main_with_history(tmp_path: Path):
    subprocess.run(["git", "init", "-q", "-b", "main", str(tmp_path)], check=True, timeout=30)
    _git_commit(tmp_path, "init")
    result = run_hook("pre-commit-main-guard.sh", cwd=tmp_path)
    assert result.returncode == 1
    assert "topic branch" in result.stderr
    # the deliberate-exception bypass fires only here (on main, with history)
    assert run_hook("pre-commit-main-guard.sh", cwd=tmp_path,
                    env_extra={"VIBECODE_ALLOW_MAIN": "1"}).returncode == 0


def test_main_guard_allows_initial_commit_on_main(tmp_path: Path):
    # The first commit in a fresh repo must pass - there is no branch to
    # switch to yet.
    subprocess.run(["git", "init", "-q", "-b", "main", str(tmp_path)], check=True, timeout=30)
    assert run_hook("pre-commit-main-guard.sh", cwd=tmp_path).returncode == 0


def test_main_guard_allows_topic_branch_and_bypass(tmp_path: Path):
    subprocess.run(["git", "init", "-q", "-b", "dev/topic", str(tmp_path)], check=True, timeout=30)
    assert run_hook("pre-commit-main-guard.sh", cwd=tmp_path).returncode == 0
    assert run_hook("pre-commit-main-guard.sh", cwd=tmp_path,
                    env_extra={"VIBECODE_ALLOW_MAIN": "1"}).returncode == 0




def test_hook_scripts_are_executable():
    for name in ("session-health.sh", "pre-commit-main-guard.sh"):
        mode = (HOOKS / name).stat().st_mode
        assert mode & stat.S_IXUSR, f"{name} must be executable"
