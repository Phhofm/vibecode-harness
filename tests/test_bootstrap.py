"""Tests for bootstrap.sh — dry-run by design, so no network is touched.

The real end-to-end proof runs in CI (ubuntu container, real clone +
install + verify-tools); these tests pin the sequencing, the
prerequisite messaging, and the argument handling without side effects.
"""
from __future__ import annotations

import json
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
        cwd=str(home),  # .polycheck.yml and hooks are repo-relative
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
    """git stub: rev-parse HEAD and ls-remote (None = fail). Matches on
    the whole argv because bootstrap calls `git -C <dir> <subcommand>`."""
    ls = (
        f"printf '%s\\tHEAD\\n' '{remote_head}' ;;\n  "
        if remote_head
        else "exit 128 ;;\n  "
    )
    return stub_bin(
        home,
        "git",
        "case \"$*\" in\n"
        "  *'git version'*) echo 'git version 2.43.0' ;;\n"
        "  *'rev-parse'*) echo '1111111111111111111111111111111111111111' ;;\n"
        f"  *'ls-remote'*) {ls}"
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


# --- --health --json: machine-readable reports for agent consumption -------


def health_json_env(tmp_path: Path, *, clone_version: str, skill_version: str,
                    remote_head: str | None, pypi: str | None) -> None:
    make_clone(tmp_path, repo_version=clone_version)
    write_skill(tmp_path, ".kilo/skills/vibecode", skill_version)
    stub_bin(tmp_path, "pipx", "echo 'pipx 1.8.0'")
    stub_polycheck(tmp_path)
    stub_git(tmp_path, remote_head=remote_head)
    stub_curl(tmp_path, pypi_version=pypi)
    for util in ("cat", "awk", "python3"):
        stub_delegate(tmp_path, util)


def test_health_json_emits_pure_machine_readable_report(tmp_path: Path):
    health_json_env(
        tmp_path, clone_version="2.17", skill_version="2.17",
        remote_head="1111111111111111111111111111111111111111",
        pypi="0.3.22",
    )
    result = run_bootstrap(tmp_path, "--health", "--json", hermetic=True,
                           path=tmp_path / "bin")
    assert result.returncode == 0, result.stdout + result.stderr
    # stdout must be PURE json — agents pipe it straight into a parser.
    data = json.loads(result.stdout)
    assert data["ok"] is True
    assert data["issues"] == []
    states = {p["name"]: p["state"] for p in data["prerequisites"]}
    assert states["git"] == "ok" and states["pipx"] == "ok"
    assert data["skill_repo"] == {"state": "sync", "version": "2.17"}
    assert data["skill_hosts"][0] == {"host": "kilo", "state": "ok",
                                      "version": "2.17"}
    assert data["polycheck"] == {"installed": "0.3.22", "latest": "0.3.22",
                                 "state": "current"}
    assert data["doctor"]["ready"] == 1
    assert data["doctor"]["applicable"] == 2
    assert data["doctor"]["missing_agent"] == ["zizmor"]
    assert data["doctor"]["missing_human"] == ["coverage"]
    assert data["verify_tools"] == {"state": "ok"}


def test_health_json_reports_stale_host_and_exits_1(tmp_path: Path):
    health_json_env(
        tmp_path, clone_version="2.16", skill_version="2.12",
        remote_head="1111111111111111111111111111111111111111",
        pypi="0.3.22",
    )
    result = run_bootstrap(tmp_path, "--health", "--json", hermetic=True,
                           path=tmp_path / "bin")
    assert result.returncode == 1, result.stdout + result.stderr
    data = json.loads(result.stdout)
    assert data["ok"] is False
    assert any("stale" in i["message"] for i in data["issues"])
    assert data["skill_hosts"][0]["state"] == "stale"
    assert data["verify_tools"] == {"state": "ok"}


def test_health_json_tolerates_offline(tmp_path: Path):
    health_json_env(
        tmp_path, clone_version="2.16", skill_version="2.16",
        remote_head=None, pypi=None,
    )
    result = run_bootstrap(tmp_path, "--health", "--json", hermetic=True,
                           path=tmp_path / "bin")
    assert result.returncode == 0, result.stdout + result.stderr
    data = json.loads(result.stdout)
    assert data["ok"] is True
    assert data["skill_repo"]["state"] == "offline"
    assert data["polycheck"]["state"] == "unknown"


def test_json_without_health_fails_with_hint(tmp_path: Path):
    result = run_bootstrap(tmp_path, "--json")
    assert result.returncode == 1
    assert "--json requires --health" in result.stderr


def test_health_json_works_without_python3(tmp_path: Path):
    """The JSON report exists exactly for broken machines — it must not
    itself depend on python3. Prereq gaps stay visible; the PyPI and
    doctor checks degrade to their unknown/absent states."""
    write_skill(tmp_path, ".kilo/skills/vibecode", "2.17")
    stub_bin(tmp_path, "pipx", "echo 'pipx 1.8.0'")
    stub_polycheck(tmp_path)
    stub_git(tmp_path, remote_head=None)
    stub_curl(tmp_path, pypi_version=None)
    for util in ("cat", "awk"):
        stub_delegate(tmp_path, util)
    result = run_bootstrap(tmp_path, "--health", "--json", hermetic=True,
                           path=tmp_path / "bin")
    assert result.returncode == 1, result.stdout + result.stderr
    data = json.loads(result.stdout)
    assert data["ok"] is False
    states = {p["name"]: p["state"] for p in data["prerequisites"]}
    assert states["python3"] == "missing"
    assert data["polycheck"]["state"] == "unknown"
    assert "doctor" not in data, "doctor record requires python3 (polycheck's own dep)"
    assert data["verify_tools"] == {"state": "ok"}


def test_health_green_outro_prints_the_starter_prompt(tmp_path: Path):
    """The last thing a green --health prints is the ready-to-paste
    starter prompt for the fresh chat window — the load-verification
    moment (Phips answering IS the proof the skill is alive)."""
    health_json_env(
        tmp_path, clone_version="2.27", skill_version="2.27",
        remote_head="1111111111111111111111111111111111111111",
        pypi="0.3.22",
    )
    result = run_bootstrap(tmp_path, "--health", hermetic=True, path=tmp_path / "bin")
    assert result.returncode == 0, result.stdout + result.stderr
    out = result.stdout + result.stderr
    assert "open a fresh chat window in your project folder" in out
    assert "Load the vibecode skill and start the onboarding." in out
    assert "If Phips does not answer" in out


def test_health_reports_skill_at_probed_config_location(tmp_path: Path):
    """The laptop failure mode: kilo lives at ~/.config/kilo on real
    machines — --health must check the locations agents actually read
    (the probed candidates), not the hardcoded legacy ones. Only the
    config location exists here: exactly the laptop scenario."""
    make_clone(tmp_path, repo_version="2.27")
    cfg_kilo = tmp_path / ".config" / "kilo" / "skills" / "vibecode"
    cfg_kilo.mkdir(parents=True)
    (cfg_kilo / "SKILL.md").write_text(
        "name: vibecode\nversion: 2.27\n", encoding="utf-8"
    )
    stub_bin(tmp_path, "pipx", "echo 'pipx 1.8.0'")
    stub_polycheck(tmp_path)
    stub_git(tmp_path, remote_head=None)
    stub_curl(tmp_path, pypi_version=None)
    for util in ("cat", "awk", "python3"):
        stub_delegate(tmp_path, util)
    result = run_bootstrap(tmp_path, "--health", hermetic=True, path=tmp_path / "bin")
    assert result.returncode == 0, result.stdout + result.stderr
    assert ".config/kilo" in result.stdout, (
        "the health must report the skill at the probed location"
    )
    assert "stale" not in result.stdout.lower(), result.stdout + result.stderr


def test_check_update_reports_behind(tmp_path: Path):
    git_sh = ("#!/bin/sh\n"
              "case \"$1 $2\" in\n"
              "  'rev-parse --is-inside-work-tree') echo true ;;\n"
              "  'fetch origin') exit 0 ;;\n"
              "  'rev-list --count') echo 3 ;;\n"
              "esac\nexit 0\n")
    stub_bin(tmp_path, "git", git_sh)
    result = run_bootstrap(tmp_path, "--check-update", hermetic=True, path=tmp_path / "bin")
    assert result.returncode == 0, result.stdout + result.stderr
    assert "behind origin/main by 3" in result.stdout + result.stderr


def test_check_update_reports_current(tmp_path: Path):
    git_sh = ("#!/bin/sh\n"
              "case \"$1 $2\" in\n"
              "  'rev-parse --is-inside-work-tree') echo true ;;\n"
              "  'fetch origin') exit 0 ;;\n"
              "  'rev-list --count') echo 0 ;;\n"
              "esac\nexit 0\n")
    stub_bin(tmp_path, "git", git_sh)
    result = run_bootstrap(tmp_path, "--check-update", hermetic=True, path=tmp_path / "bin")
    assert result.returncode == 0, result.stdout + result.stderr
    assert "up to date" in result.stdout + result.stderr


def test_version_badge_matches_bootstrap_version():
    """The version lives in two places (bootstrap.sh, README badge); pin
    them together instead of trusting manual sync (vibecode §3)."""
    import re

    version = re.search(
        r'^VERSION="([^"]+)"', (REPO / "bootstrap.sh").read_text(encoding="utf-8"), re.M
    )
    badge = re.search(
        r"badge/version-([0-9.]+)-blue", (REPO / "README.md").read_text(encoding="utf-8")
    )
    assert version and badge, "both the VERSION constant and the badge must exist"
    assert version.group(1) == badge.group(1)
