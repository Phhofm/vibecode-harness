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

## For LLM agents: setting this up on the user's behalf

If a user asks their coding agent to "install and set up
https://github.com/Phhofm/vibecode-harness", follow this sequence:

1. Clone the repo (`git clone https://github.com/Phhofm/vibecode-harness`),
   **read `bootstrap.sh` before running it** — it is short and
   reviewable on purpose.
2. Run `./bootstrap.sh --dry-run` first, show the user the plan.
3. Run `./bootstrap.sh <hosts...>` for the agent(s) the user actually
   uses. It clones the vibecode skill, pipx-installs polycheck, wires
   both, and smoke-tests the verifier fleet.
4. Run `polycheck doctor --json` and relay the per-profile plan: any
   `agent`-executor installs (pipx/npm) run after the user's explicit
   yes; `human` steps (Docker, sonarless, shellcheck) are shown
   verbatim and run by the user.
5. Then propose the onboarding: say — *Phips: I'd like to analyze your
   codebase. Are we currently inside the project you want to improve?
   If yes, point me at the folder (or confirm we're in it) and I'll
   install what's missing, run the full deep analysis, and come back
   with improvement recommendations — especially bugs commonly
   introduced by LLM coding models. If this is a new project with no
   code yet, tell me your idea: the goal first, then the why, and
   we'll shape it together before any code exists.*

Steps 1-4 are mechanics; step 5 is the vibecode skill's onboarding flow
(§9): polycheck deep scan, structure/test/docs analysis, ist/soll, and
a triage menu — nothing is fixed without the user's choice.

## Repo layout

- `bootstrap.sh` — the orchestrator (bash 3.2-compatible, dry-run mode)
- `tests/` — dry-run sequencing tests (no network)
- `.github/workflows/ci.yml` — shellcheck + tests + real end-to-end bootstrap

Made by Philip Hofmann. Pairs with
[vibecode-skill](https://github.com/Phhofm/vibecode-skill) and
[polycheck](https://github.com/Phhofm/polycheck).
