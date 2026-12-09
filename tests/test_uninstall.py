"""Tests for bootstrap.sh --uninstall — the removal inventory, the
order (hooks before the toolchain), the dry-run honesty, and the
safe defaults (outputs/baselines survive)."""
from __future__ import annotations

from pathlib import Path

from test_bootstrap import run_bootstrap, stub_bin, stub_delegate


def _full_fixture(tmp_path: Path) -> dict:
    """A machine with the full stack installed: kilo + claude skills,
    marker blocks in both instruction files, polycheck via pipx, the
    init artifacts, and a polycheck pre-push hook."""
    kilo = tmp_path / ".config" / "kilo"  # the probed location (the laptop scenario)
    skills = kilo / "skills" / "vibecode"
    skills.mkdir(parents=True)
    (skills / "SKILL.md").write_text("name: vibecode\nversion: 2.29\n", encoding="utf-8")
    agents = kilo / "AGENTS.md"
    agents.write_text(
        "# my notes\n\n"
        "# >>> vibecode skill >>>\n"
        "vibecode skill: v2.29\n"
        "rulebook line\n"
        "# <<< vibecode skill <<<\n\n"
        "more notes\n",
        encoding="utf-8",
    )
    claude = tmp_path / ".claude"
    (claude / "skills" / "vibecode").mkdir(parents=True)
    (claude / "skills" / "vibecode" / "SKILL.md").write_text(
        "name: vibecode\n", encoding="utf-8"
    )
    claudemd = claude / "CLAUDE.md"
    claudemd.write_text(
        "# >>> vibecode skill >>>\nblock\n# <<< vibecode skill <<<\n",
        encoding="utf-8",
    )
    # polycheck init artifacts
    (tmp_path / ".polycheck.yml").write_text("profile: default\n", encoding="utf-8")
    poly = []
    for rel in (".config/kilo/commands/polycheck.md",
                ".config/kilo/agents/polycheck-reviewer.md",
                ".claude/skills/polycheck/SKILL.md",
                ".claude/agents/polycheck-reviewer.md"):
        f = tmp_path / rel
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_text("polycheck\n", encoding="utf-8")
        poly.append(f)
    hookdir = tmp_path / ".git" / "hooks"
    hookdir.mkdir(parents=True)
    (hookdir / "pre-push").write_text(
        "#!/bin/sh\n# installed by polycheck init --git-hook pre-push\npolycheck run . --profile pr\n",
        encoding="utf-8",
    )
    # the outputs that must survive
    reports = tmp_path / "polycheck-reports"
    reports.mkdir()
    (reports / "polycheck-report.json").write_text("{}", encoding="utf-8")
    (tmp_path / "polycheck-baseline.json").write_text("[]", encoding="utf-8")
    # pipx stub that records the uninstall call
    stub = stub_bin(tmp_path, "pipx", "echo 'pipx $@'")
    stub_delegate(tmp_path, "rm")  # the uninstall removes files
    return {"stub": stub, "agents": agents, "claudemd": claudemd,
            "kilo_skills": skills, "claude_skills": claude / "skills" / "vibecode",
            "poly": poly}


def test_uninstall_dry_run_prints_plan_and_removes_nothing(tmp_path: Path):
    fx = _full_fixture(tmp_path)
    result = run_bootstrap(tmp_path, "--uninstall", "--dry-run", "--yes",
                           hermetic=True, path=f"{tmp_path / 'bin'}:/usr/bin:/bin")
    assert result.returncode == 0, result.stdout + result.stderr
    out = result.stdout + result.stderr
    assert "would remove" in out.lower()
    # the order: the pre-push hook is listed BEFORE the pipx toolchain
    hook_pos = out.lower().index("pre-push")
    pipx_pos = out.lower().index("pipx uninstall")
    assert hook_pos < pipx_pos, "hooks before the toolchain they call"
    # nothing removed
    assert fx["kilo_skills"].exists() and fx["claude_skills"].exists()
    assert fx["agents"].exists() and "vibecode skill: v2.29" in fx["agents"].read_text(encoding="utf-8")
    assert (tmp_path / ".polycheck.yml").exists()
    assert (tmp_path / ".git" / "hooks" / "pre-push").exists()
    assert all(p.exists() for p in fx["poly"]), "dry-run removes nothing"


def test_uninstall_dry_run_plan_mentions_manual_mcp_cleanup(tmp_path: Path):
    """The plan must agree with itself: the MCP JSONC entries are the one
    thing --uninstall never touches, so the dry-run preview has to say so
    instead of surprising the user mid-run."""
    _full_fixture(tmp_path)
    result = run_bootstrap(tmp_path, "--uninstall", "--dry-run", "--yes",
                           hermetic=True, path=f"{tmp_path / 'bin'}:/usr/bin:/bin")
    assert result.returncode == 0, result.stdout + result.stderr
    out = result.stdout + result.stderr
    assert "kilo.jsonc / opencode.jsonc / .claude.json" in out, out
    assert "manual" in out.lower(), out


def test_uninstall_removes_inventory_and_keeps_outputs(tmp_path: Path):
    fx = _full_fixture(tmp_path)
    result = run_bootstrap(tmp_path, "--uninstall", "--yes",
                           hermetic=True, path=f"{tmp_path / 'bin'}:/usr/bin:/bin")
    assert result.returncode == 0, result.stdout + result.stderr
    # the skill dirs are gone
    assert not fx["kilo_skills"].exists()
    assert not fx["claude_skills"].exists()
    # the marker blocks are gone, the surrounding content intact
    claudemd = fx["claudemd"].read_text(encoding="utf-8")
    assert "vibecode skill" not in claudemd
    # the polycheck init artifacts are gone
    assert not (tmp_path / ".polycheck.yml").exists()
    assert not (tmp_path / ".git" / "hooks" / "pre-push").exists()
    assert all(not p.exists() for p in fx["poly"]), "init artifacts removed"
    # the pipx uninstall was invoked
    stub_out = (result.stdout + result.stderr)
    assert "uninstall polycheck" in stub_out
    # the outputs/baselines survive (the safe default)
    assert (tmp_path / "polycheck-reports" / "polycheck-report.json").exists()
    assert (tmp_path / "polycheck-baseline.json").exists()


def test_uninstall_marker_block_removed_but_rest_intact(tmp_path: Path):
    fx = _full_fixture(tmp_path)
    run_bootstrap(tmp_path, "--uninstall", "--yes", hermetic=True, path=f"{tmp_path / 'bin'}:/usr/bin:/bin")
    agents = fx["agents"].read_text(encoding="utf-8")
    assert agents == "# my notes\n\n\nmore notes\n", agents
