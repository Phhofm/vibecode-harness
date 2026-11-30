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


def test_update_dry_run_upgrades_and_skips_install_only_steps(tmp_path: Path):
    bin_dir = stub_bin(tmp_path, "pipx", "echo 'pipx 1.8.0'")
    result = run_bootstrap(tmp_path, "kilo", "--update", "--dry-run", path=bin_dir)
    assert result.returncode == 0, result.stdout + result.stderr
    out = result.stdout + result.stderr
    for marker in (
        "1/4 Prerequisites",
        "2/4 Fetching",
        "3/4 polycheck",
        "4/4 Updating",
        "[dry-run] git clone",
        "install.sh kilo",  # printed with its absolute path
    ):
        assert marker in out, f"missing: {marker}"
    # polycheck is install-or-upgrade depending on presence; either is an
    # update of the tool to the latest release.
    assert (
        "[dry-run] pipx install polycheck" in out
        or "[dry-run] pipx upgrade polycheck" in out
    ), "polycheck not upgraded/installed"
    # Install-only steps must not run on an update: init rewires hosts,
    # the analyzer prompt re-asks consent, verify-tools re-smoke-tests.
    for absent in (
        "polycheck init",
        "5/7",
        "6/7",
        "7/7",
        "verify-tools",
    ):
        assert absent not in out, f"unexpected in update mode: {absent}"
    assert not (tmp_path / ".vibecode-harness").exists(), "dry run wrote files"


def test_update_detects_hosts_with_an_installed_skill_only(tmp_path: Path):
    # An agent dir without the skill (pi) must not be selected: update
    # targets hosts where the skill is already installed, not every
    # agent that happens to exist.
    for skill_dir in (
        ".kilo/skills/vibecode",
        ".claude/skills/vibecode",
        ".pi/agent",  # agent dir exists, skill does not
    ):
        (tmp_path / skill_dir).mkdir(parents=True)
    bin_dir = stub_bin(tmp_path, "pipx", "echo 'pipx 1.8.0'")
    result = run_bootstrap(tmp_path, "--update", "--dry-run", path=bin_dir)
    assert result.returncode == 0, result.stdout + result.stderr
    out = result.stdout + result.stderr
    assert "updating skill on: kilo claude" in out
    assert "install.sh pi" not in out


def test_update_without_detected_hosts_fails_with_hint(tmp_path: Path):
    bin_dir = stub_bin(tmp_path, "pipx", "echo 'pipx 1.8.0'")
    # --dry-run: the hint fires in update_hosts' control flow, and the
    # dry run keeps fetch_repos from cloning for real.
    result = run_bootstrap(tmp_path, "--update", "--dry-run", path=bin_dir)
    assert result.returncode == 1
    out = result.stdout + result.stderr
    assert "no installed vibecode skill found" in out
    assert "full bootstrap" in out


def stub_polycheck(home: Path) -> str:
    """A polycheck stub answering the three calls health mode makes."""
    doctor_json = (
        '{"profile_plan":{"default":{"applicable":2,"ready":1,'
        '"missing":[{"name":"zizmor","executor":"agent"},'
        '{"name":"coverage","executor":"human"}]}}}'
    )
    return stub_bin(
        home,
        "polycheck",
        "case \"$1\" in\n"
        "  --version) echo 'polycheck 0.3.22' ;;\n"
        f"  doctor) printf '%s\\n' '{doctor_json}' ;;\n"
        "  verify-tools) echo 'Verification complete.' ;;\n"
        "  *) : ;;\n"
        "esac\n"
        "exit 0",
    )


def stub_git(home: Path, remote_head: str | None) -> str:
    """git stub: --version, rev-parse HEAD, ls-remote (None = fail)."""
    ls = (
        f"printf '%s\\tHEAD\\n' '{remote_head}' ;;\n  "
        if remote_head
        else "exit 128 ;;\n  "
    )
    return stub_bin(
        home,
        "git",
        "case \"$1 $2\" in\n"
        "  '--version '*) echo 'git version 2.43.0' ;;\n"
        "  'rev-parse HEAD') echo '1111111111111111111111111111111111111111' ;;\n"
        f"  'ls-remote'*) {ls}"
        "  *) : ;;\n"
        "esac\n"
        "exit 0",
    )


def stub_curl(home: Path, pypi_version: str | None) -> str:
    if pypi_version:
        hit = f"printf '%s' '{{\"info\":{{\"version\":\"{pypi_version}\"}}}}' ;;\n  "
    else:
        hit = "exit 7 ;;\n  "
    return stub_bin(
        home,
        "curl",
        "case \"$*\" in\n"
        f"  *'pypi.org'*) {hit}"
        "  *) : ;;\n"
        "esac\n"
        "exit 0",
    )


def write_skill(home: Path, rel: str, version: str) -> None:
    skill_md = home / rel / "SKILL.md"
    skill_md.parent.mkdir(parents=True, exist_ok=True)
    skill_md.write_text(f"---\nname: vibecode\nversion: {version}\n---\n")


def make_clone(home: Path, repo_version: str) -> Path:
    """A minimal skill 'clone': .git marker + SKILL.md + git metadata."""
    clone = home / ".vibecode-harness" / "vibecode-skill"
    (clone / ".git").mkdir(parents=True)
    skill_md = clone / "vibecode" / "SKILL.md"
    skill_md.parent.mkdir(parents=True)
    skill_md.write_text(
        f"---\nname: vibecode\nversion: {repo_version}\n---\n"
    )
    return clone


def test_health_reports_every_section_and_passes(tmp_path: Path):
    write_skill(tmp_path, ".kilo/skills/vibecode", "2.16")
    stub_bin(tmp_path, "pipx", "echo 'pipx 1.8.0'")
    stub_polycheck(tmp_path)
    stub_git(tmp_path, remote_head=None)
    stub_curl(tmp_path, pypi_version="0.3.22")
    for util in ("cat", "awk", "python3"):
        stub_delegate(tmp_path, util)
    result = run_bootstrap(tmp_path, "--health", hermetic=True,
                           path=tmp_path / "bin")
    assert result.returncode == 0, result.stdout + result.stderr
    out = result.stdout + result.stderr
    for marker in (
        "1/6 Prerequisites",
        "2/6 Skill repo",
        "3/6 Skill installs",
        "4/6 polycheck",
        "5/6 Analyzer readiness",
        "6/6 Verifier smoke test",
        "all checks passed",
    ):
        assert marker in out, f"missing: {marker}"
    assert "polycheck 0.3.22" in out
    assert "polycheck install -y zizmor" in out, "agent-class fix not suggested"
    assert "coverage" in out, "human-class gap not reported"
    assert not (tmp_path / ".vibecode-harness").exists(), "health wrote files"


def test_health_flags_stale_installed_skill(tmp_path: Path):
    make_clone(tmp_path, repo_version="2.16")
    write_skill(tmp_path, ".kilo/skills/vibecode", "2.12")
    stub_bin(tmp_path, "pipx", "echo 'pipx 1.8.0'")
    stub_polycheck(tmp_path)
    stub_git(tmp_path, remote_head="1111111111111111111111111111111111111111")
    stub_curl(tmp_path, pypi_version="0.3.22")
    for util in ("cat", "awk", "python3"):
        stub_delegate(tmp_path, util)
    result = run_bootstrap(tmp_path, "--health", hermetic=True,
                           path=tmp_path / "bin")
    assert result.returncode == 1, result.stdout + result.stderr
    out = result.stdout + result.stderr
    assert "stale" in out, out
    assert "2.12" in out and "2.16" in out
    assert "--update" in out, "fix suggestion missing"


def test_health_tolerates_offline(tmp_path: Path):
    make_clone(tmp_path, repo_version="2.16")
    write_skill(tmp_path, ".kilo/skills/vibecode", "2.16")
    stub_bin(tmp_path, "pipx", "echo 'pipx 1.8.0'")
    stub_polycheck(tmp_path)
    stub_git(tmp_path, remote_head=None)  # ls-remote fails
    stub_curl(tmp_path, pypi_version=None)  # pypi unreachable
    for util in ("cat", "awk", "python3"):
        stub_delegate(tmp_path, util)
    result = run_bootstrap(tmp_path, "--health", hermetic=True,
                           path=tmp_path / "bin")
    assert result.returncode == 0, result.stdout + result.stderr
    out = result.stdout + result.stderr
    assert "offline" in out.lower(), "offline condition not reported"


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
