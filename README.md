# vibecode-harness

Two good tools that need four manual setup steps to work together are
tools most people never combine — the setup friction wins. This repo is
the missing one command: it wires Philip Hofmann's coding harness onto
a machine in one reviewable step, and proves the verifiers actually
work before you ever point them at real code.

One command that turns any machine with a coding agent into that
harness:

- **vibecode skill** — the operating rulebook every coding task follows
  (understand before coding, TDD, simplicity ladder, security checklist,
  verification before completion) plus the repo onboarding flow that
  analyzes structure, test tiers, and docs, then proposes improvements
  — never silently fixing anything.
- **polycheck** — a static-analysis verifier fleet (ruff, mypy, semgrep,
  gitleaks, vulture, deptry, pip-audit, shellcheck, SonarQube via
  sonarless, …) with an MCP server, honest coverage reporting, and a
  triage/suppress/baseline loop.

## One command

```bash
git clone https://github.com/Phhofm/vibecode-harness
cd vibecode-harness
./bootstrap.sh
```

The bootstrap detects which agent directories exist (Kilo, Claude Code,
OpenCode, pi, Codex), clones the (public) vibecode skill into
`~/.vibecode-harness/` and installs polycheck from PyPI via pipx, wires the skill into
your agent's chat (stamped instruction block), runs `polycheck init`,
then smoke-tests the verifier fleet with `polycheck verify-tools` —
seeded defects, so a silently broken analyzer fails here instead of in
your code.

Then, in any project, say: **"onboard this repo"** — the skill runs the
polycheck deep scan, analyzes structure / tests / docs, and proposes an
improvement plan. Nothing is fixed without your approval.

## What bootstrap.sh installs — and what it refuses to

Installed directly (package managers, reviewable): polycheck via pipx,
both repos via git clone.

Never installed by the script (printed instead, you run them):

- **Docker** — system-level install, OS-specific.
- **sonarless** (SonarQube runner) — `curl | bash` is remote code
  execution; the command is shown, you pull the trigger.
- **shellcheck / hadolint / actionlint** — apt/brew one-liners shown.

Missing pieces are never silent: `polycheck doctor` reports the
per-profile plan with agent-executable vs human-executable steps, and
your agent re-verifies readiness before any scan.

## Windows

v1 targets Linux and macOS. On Windows, run `bootstrap.sh` from Git Bash
or WSL (pipx, Docker Desktop, and shellcheck via scoop/choco all work).
The polycheck verifier flags already handle Windows console behavior.

## Tested on

Development and testing happen on **Ubuntu Budgie** (Linux) with the
**Kilo Code** VS Code extension as the primary agent host, driven by
GLM models. The tools are built to be portable (Linux + macOS first;
Windows via Git Bash/WSL), but treat other OSes and hosts as
less-tested — reports welcome.

## Verify before trusting

```bash
./bootstrap.sh --dry-run          # prints every step, changes nothing
polycheck verify-tools            # seeded-defect smoke test for the fleet
polycheck doctor --json <repo>    # per-profile readiness + setup plan
```

CI runs the real bootstrap in an ubuntu container on every push: clone →
install → wire → verify-tools.

## Repo layout

- `bootstrap.sh` — the orchestrator (bash 3.2-compatible, dry-run mode)
- `tests/` — dry-run sequencing tests (no network)
- `.github/workflows/ci.yml` — shellcheck + tests + real end-to-end bootstrap

Made by Philip Hofmann. Pairs with
[vibecode-skill](https://github.com/Phhofm/vibecode-skill) and
[polycheck](https://github.com/Phhofm/polycheck).
