"""Tests for bootstrap.sh — dry-run by design, so no network is touched.

The real end-to-end proof runs in CI (ubuntu container, real clone +
install + verify-tools); these tests pin the sequencing, the
prerequisite messaging, and the argument handling without side effects.
"""
from __future__ import annotations

import os
import shutil
import subprocess
from pathlib import Path

REPO = Path(__file__).parent.parent
BOOTSTRAP = REPO / "bootstrap.sh"
# Absolute path: when a test passes a hermetic PATH, the child env must
# not be used to find bash itself.
BASH = shutil.which("bash") or "/bin/bash"


def run_bootstrap(
    home: Path, *args: str, path: str | None = None, hermetic: bool = False
) -> subprocess.CompletedProcess:
    env = dict(os.environ)
    if hermetic:
        # Only the given dir: system tools cannot leak in (e.g. /usr/bin/pipx).
        env["PATH"] = str(path)
    else:
        env["PATH"] = (f"{path}{os.pathsep}" if path else "") + "/usr/bin:/bin"
    env["HOME"] = str(home)
    return subprocess.run(
        [BASH, str(BOOTSTRAP), *args],
        env=env,
        capture_output=True,
        text=True,
        timeout=60,
        check=False,  # the tests assert on returncode and output themselves
    )


def stub_bin(home: Path, name: str, body: str) -> str:
    bin_dir = home / "bin"
    bin_dir.mkdir(parents=True, exist_ok=True)
    script = bin_dir / name
    script.write_text(f"#!/bin/sh\n{body}\n")
    script.chmod(0o755)
    return str(bin_dir)


def stub_delegate(home: Path, name: str) -> None:
    """A stub that delegates to the real binary — for hermetic PATHs that
    still need working coreutils (cat, head)."""
    real = shutil.which(name)
    assert real, f"{name} not found on the test runner's PATH"
    stub_bin(home, name, f'exec {real} "$@"')


def test_dry_run_prints_every_step_and_changes_nothing(tmp_path: Path):
    bin_dir = stub_bin(tmp_path, "pipx", "echo 'pipx 1.8.0'")
    result = run_bootstrap(tmp_path, "kilo", "--dry-run", path=bin_dir)
    assert result.returncode == 0, result.stdout + result.stderr
    out = result.stdout + result.stderr
    for marker in (
        "1/7 Prerequisites",
        "2/7 Fetching",
        "3/7 Installing polycheck",
        "4/7 Wiring",
        "5/7 Installing the agent-installable",
        "6/7 Smoke test",
        "7/7 Done",
        "[dry-run] git clone",
        "[dry-run] pipx install polycheck",
        "[dry-run] polycheck init --host kilo",
        "[dry-run] polycheck install (agent-executable analyzers, per the doctor plan)",
        "[dry-run] polycheck verify-tools",
    ):
        assert marker in out, f"missing: {marker}"
    assert not (tmp_path / ".vibecode-harness").exists(), "dry run wrote files"


def test_missing_pipx_names_os_specific_fixes_and_fails(tmp_path: Path):
    # A PATH containing ONLY stubs: git and python3 exist, pipx does not —
    # so the machine's own pipx (e.g. ~/.local/bin) cannot leak in.
    stubs = stub_bin(tmp_path, "git", "echo 'git version 2.43.0'")
    stub_bin(tmp_path, "python3", "echo 'Python 3.12.3'")
    # The script needs working coreutils on PATH (cat for heredocs, head
    # for version pipes) — delegate to the runner's real ones.
    for util in ("cat", "head"):
        stub_delegate(tmp_path, util)
    result = run_bootstrap(tmp_path, path=stubs, hermetic=True)
    assert result.returncode == 1
    out = result.stdout + result.stderr
    for fix in (
        "sudo apt install pipx",
        "brew install pipx",
        "sudo dnf install pipx",
        "let it help",
    ):
        assert fix in out, f"missing remediation: {fix}"


def test_unknown_host_or_argument_fails(tmp_path: Path):
    result = run_bootstrap(tmp_path, "nonsense")
    assert result.returncode == 1
    assert "unknown argument or host" in result.stderr


def test_help_exits_zero_and_lists_hosts(tmp_path: Path):
    result = run_bootstrap(tmp_path, "--help")
    assert result.returncode == 0
    out = result.stdout
    for host in ("kilo", "claude", "opencode", "pi", "codex"):
        assert host in out
    assert "--dry-run" in out


def test_version_exits_zero_and_prints_version(tmp_path: Path):
    result = run_bootstrap(tmp_path, "--version")
    assert result.returncode == 0
    assert result.stdout.strip().startswith("vibecode-harness ")


def test_pi_and_codex_skip_unsupported_polycheck_init(tmp_path: Path):
    bin_dir = stub_bin(tmp_path, "pipx", "echo 'pipx 1.8.0'")
    result = run_bootstrap(tmp_path, "pi", "codex", "--dry-run", path=bin_dir)
    assert result.returncode == 0, result.stdout + result.stderr
    out = result.stdout + result.stderr
    assert "install.sh pi" in out
    assert "install.sh codex" in out
    assert "polycheck init --host pi" not in out
    assert "polycheck init --host codex" not in out
    assert "no native 'pi' target yet" in out
    assert "no native 'codex' target yet" in out
