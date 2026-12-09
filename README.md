[![CI](https://github.com/Phhofm/vibecode-harness/actions/workflows/ci.yml/badge.svg)](https://github.com/Phhofm/vibecode-harness/actions/workflows/ci.yml)
[![Version](https://img.shields.io/badge/version-0.3.5-blue.svg)](README.md)

# vibecode-harness

One-command setup that turns any machine with an AI coding agent into a verified, disciplined engineering harness.

## Why

Two good tools that take four manual setup steps to combine are tools most people never wire together. Even when they do, silently broken linters give false confidence and unguided agents erode codebases turn by turn — SlopCodeBench measured it: structural erosion rises in 80% of agent trajectories and verbosity in 89.8%, and no agent solved any problem end-to-end ([arXiv:2603.24755](https://arxiv.org/abs/2603.24755)).

`vibecode-harness` removes the setup friction and proves your verifiers actually detect defects before pointing them at real code.

## How It Works

```text
  bootstrap.sh ──▶ clone vibecode-skill + pipx install polycheck
                        │
                        ▼
             wire agent + verify-tools (seeded-defect smoke test)
                        │
                        ▼
          "onboard this repo" ──▶ deep scan / triage  (or brainstorm if empty)
```

`bootstrap.sh` chains two standalone tools in one reviewable pass, without ever piping remote scripts into a shell:

1. **Clones `vibecode-skill`** (with authenticated `gh` fallback when an anonymous clone fails) and wires it into your agent's skills + session instructions (`AGENTS.md` / `CLAUDE.md`) so it loads first thing in every new chat.
2. **Installs `polycheck`** via `pipx` and runs `polycheck init` for supported hosts (Kilo Code, Claude Code, OpenCode) plus `polycheck doctor` to plan missing analyzers.
3. **Smoke-tests the fleet** with `polycheck verify-tools` against seeded defects so broken analyzers fail immediately instead of hiding in your repo.
4. **Starts onboarding** — deep scan + triage on an existing repo, or a goal-first brainstorm in an empty workspace.

## What It Is / Best Used For

- **[vibecode-skill](https://github.com/Phhofm/vibecode-skill)** — the operating rulebook (understand before coding, TDD, simplicity ladder, security checklist, verification before completion, and the **Phips** companion).
- **[polycheck](https://github.com/Phhofm/polycheck)** — a 28-analyzer static-analysis pipeline + MCP server with anti-AI-slop metrics, honest coverage reporting, and a triage/baseline loop.

**Who it is for:** Developers and teams using **Kilo Code, Claude Code, OpenCode, pi, Codex CLI, or Antigravity** who want a repeatable, single-install coding harness across machines.

## Quickstart

### Install with an AI Agent (Recommended)

Paste this prompt into your coding agent (Claude Code, OpenCode, Kilo Code, pi, Codex, Antigravity, etc.):

```text
Inspect https://github.com/Phhofm/vibecode-harness (read README.md and DOCS.md first).

1. Check my machine's prerequisites (`git`, `python3`, `pipx`, `docker`, `sonarless`, and existing agent directories).
2. Explain what is missing — specifically note why Docker matters for polycheck (it enables SonarQube's 30+ language deep analysis via sonarless) and separate what you can install with my approval (package managers — sudo's password prompt is the consent) from commands I must run myself (remote install scripts like sonarless — never piped by an agent).
3. Summarize every file and system change you plan to make, and wait for my confirmation before running anything.
4. Once I confirm, clone and run `./bootstrap.sh`, verify readiness with `polycheck doctor --json` and `polycheck verify-tools` — if any verifier fails, diagnose and fix it (missing dependencies are agent-installable) and re-run until verify-tools is green — then run `./bootstrap.sh --health` and confirm the vibecode skill shows as current on my agent host.
5. Tell me to open a fresh chat window in the folder where my codebase lives (or where I want to start a new project) and paste as the first message: "Load the vibecode skill and start the onboarding." — skills are picked up at session start, not mid-session. The vibecode skill's own onboarding takes over there: it analyzes my workspace (or asks whether I want to start a new project and brainstorms it with me), offers the polycheck deep scan, and walks me through improvements — never fixing anything silently. If the agent doesn't answer as Phips, run `./bootstrap.sh --health`. If your repo keeps committed log folders (like `ai/`), add a per-repo `.markdownlint-cli2.jsonc` excludes file — otherwise the first markdownlint scan floods.
```

### Manual Quickstart

```bash
git clone https://github.com/Phhofm/vibecode-harness
cd vibecode-harness
./bootstrap.sh --dry-run   # preview every step first
./bootstrap.sh             # detect agents, install, wire, and verify
```

Then open your coding agent in any project and say: **`onboard this repo`**.

### Updating & Health

```bash
./bootstrap.sh --health    # read-only: is everything installed, current, and working?
./bootstrap.sh --update    # pull the skill repo, re-sync it into your agents, upgrade polycheck
```

`--health` checks all six layers (prerequisites, skill clone, per-host skill versions, polycheck vs PyPI, analyzer readiness, verifier smoke test) and prints the exact fix command for every gap — it never installs anything itself. `--health --json` emits the same report as machine-readable JSON on stdout (same exit codes) so your agent can consume it directly; the JSON emitter is pure bash, so the report works even on machines where python3 itself is missing — exactly the state it exists to report. `--update` applies the version fixes. `--update` re-syncs the skill into every agent that already has it and upgrades polycheck — it skips `polycheck init`, analyzer installs, and the smoke test, so it is safe to run any time, and ends with `install.sh --check`, which reports the installed vs. repo skill version per agent.

## Foundations & References

- **SlopCodeBench** ([arXiv:2603.24755](https://arxiv.org/abs/2603.24755)) — empirical evidence that agent-written code degrades across iterative extension: erosion rises in 80% of trajectories, verbosity in 89.8%.
- **No AI Slop Manifesto** ([slopmanifesto.com](https://www.slopmanifesto.com/)) — let deterministic linters and type-checkers catch everything they can.
- **Standalone tools:** [vibecode-skill](https://github.com/Phhofm/vibecode-skill) · [polycheck](https://github.com/Phhofm/polycheck).

## Documentation

See **[DOCS.md](DOCS.md)** for full `bootstrap.sh` flags, exact per-host file paths, Docker/`sonarless` setup, Windows (WSL/Git Bash) instructions, security boundaries, and troubleshooting.
