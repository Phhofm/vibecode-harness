# vibecode-harness Documentation

Detailed reference for `bootstrap.sh`, host wiring, security boundaries, and troubleshooting.

---

## CLI Usage & Flags

```bash
./bootstrap.sh [hosts...] [--dir DIR] [--dry-run] [--yes]
./bootstrap.sh --update [hosts...] [--dir DIR] [--dry-run]
```

| Flag / Arg | Default | Description |
|------------|---------|-------------|
| `hosts...` | Auto-detected | Any of: `kilo`, `claude`, `opencode`, `pi`, `codex`. Auto-detects existing agent directories when omitted; prompts interactively if none exist. In `--update` mode, auto-detects hosts that already have the skill installed. |
| `--dir DIR` | `~/.vibecode-harness` | Directory where `vibecode-skill` is cloned/updated. |
| `--dry-run` | Off | Prints every step without modifying files or installing packages. |
| `--yes` | Off | Auto-confirms installing agent-executable analyzers from `polycheck doctor`. |
| `--update` | Off | Update-only pass: pulls the skill repo, re-syncs it into wired agents via `install.sh`, and upgrades polycheck. Skips `polycheck init`, analyzer installs, and the smoke test. Ends with the installer's own `install.sh --check` per-host version report. |
| `--health` | Off | Read-only check (never installs anything): prerequisites, skill-clone sync vs remote, per-host installed skill versions, polycheck vs PyPI latest, analyzer readiness via `polycheck doctor`, and the `polycheck verify-tools` smoke test. Prints the exact fix command for every gap and exits 1 when something needs attention (scriptable/CI-usable). |
| `-h`, `--help` | — | Prints usage and exits. |

### The 7 Bootstrap Steps

1. **Prerequisites:** Checks `git`, `python3` (>= 3.10), `pipx`, `docker` (warn if missing), and `sonarless` (warn if missing).
2. **Fetch skill:** Clones `Phhofm/vibecode-skill` into `$HARNESS_DIR/vibecode-skill` (or `git pull --ff-only` if present). Falls back to `gh repo clone` if anonymous clone fails.
3. **Install polycheck:** Runs `pipx install polycheck` (or `pipx upgrade polycheck`), `pipx ensurepath`, and checks `polycheck --version`.
4. **Wire hosts:** Runs `vibecode-skill/install.sh <host>` for each host, and `polycheck init --host <host> --scope global --yes` for hosts with native `polycheck init` support (`kilo`, `claude`, `opencode`).
5. **Install analyzers:** Queries `polycheck doctor --json` for missing `agent`-executable analyzers in the `deep` profile and prompts once (or uses `--yes`) before running `polycheck install -y`.
6. **Smoke test:** Runs `polycheck verify-tools` against synthetic repos with seeded defects to prove installed analyzers catch issues.
7. **Handoff:** Prints next steps (`onboard this repo`) and any remaining human-only setup warnings.

### The 4 Update Steps (`--update`)

1. **Prerequisites:** Same checks as bootstrap (git, python3, pipx; docker/sonarless warnings).
2. **Fetch skill:** `git pull --ff-only` on the existing clone (or a fresh clone if missing).
3. **polycheck:** `pipx upgrade polycheck` (installs it if somehow missing).
4. **Skill refresh:** Runs `vibecode-skill/install.sh` for every host that already has the skill (or the hosts you pass explicitly), then `install.sh --check` to print the per-host version + instruction-block report.

Update mode never re-runs `polycheck init`, never prompts for analyzers, and never smoke-tests — those are install-time steps; re-run the full bootstrap for them.

### The 6 Health Checks (`--health`)

1. **Prerequisites:** `git`, `python3`, `pipx` (issues reported), `docker` + `sonarless` (optional, informational).
2. **Skill repo clone:** exists, and local `HEAD` matches the remote (offline-tolerant).
3. **Skill installs:** per host with the skill installed, compares the installed `SKILL.md` version against the repo's — flags stale hosts and points at `--update`.
4. **polycheck:** installed version vs the latest PyPI release (offline-tolerant).
5. **Analyzer readiness:** `polycheck doctor` summary with per-gap fix commands (`polycheck install -y ...` for agent-class, manual hints for human-class).
6. **Verifier smoke test:** `polycheck verify-tools` — a verifier that silently broke fails here, not in your code.

`--health` is the "is it still good?" companion to `--update` (the "make it good again" command): run `--health` any time, apply the suggested fixes, re-run `--health` to confirm.

---

## Supported Hosts & Wired Paths

| Host | Detection Dir | `vibecode-skill` Target | `polycheck init` Global Target |
|------|---------------|-------------------------|-------------------------------|
| `kilo` | `~/.kilo` | `~/.kilo/skills/vibecode` + `~/.kilo/AGENTS.md` | `~/.config/kilo/commands/polycheck.md` + `~/.config/kilo/kilo.jsonc` |
| `claude` | `~/.claude` | `~/.claude/skills/vibecode` + `~/.claude/CLAUDE.md` | `~/.claude/skills/polycheck/SKILL.md` + `~/.claude.json` |
| `opencode` | `~/.config/opencode` | `~/.config/opencode/skills/vibecode` + `~/.config/opencode/AGENTS.md` | `~/.config/opencode/commands/polycheck.md` + `~/.config/opencode/opencode.jsonc` |
| `pi` | `~/.pi/agent` | `~/.pi/agent/skills/vibecode` + `~/.pi/agent/AGENTS.md` | *No native `polycheck init` target yet — use `polycheck` CLI directly* |
| `codex` | `~/.codex` | `~/.agents/skills/vibecode` + `~/.codex/AGENTS.md` | *No native `polycheck init` target yet — use `polycheck` CLI directly* |

Base dirs are **candidate lists probed in order** (same as the skill's
install.sh — the two scripts are kept in agreement by hand), with
per-agent env overrides winning over every candidate. See the skill's
DOCS.md path table for the full rule.

Other MCP-capable clients (such as Antigravity or Cursor) can point their MCP config at `["polycheck", "mcp"]` and load `vibecode-skill/vibecode/SKILL.md` as a skill/rulebook.

---

## Cross-repo Dependencies

The harness owns no tool logic — it chains two standalone repos, and their documented interfaces are the contract:

| Dependency | Source | Install-time steps | Verified by `--health` |
|------------|--------|--------------------|------------------------|
| [vibecode-skill](https://github.com/Phhofm/vibecode-skill) | `git clone` (or `gh repo clone` fallback) into `$HARNESS_DIR/vibecode-skill` | `install.sh <host>` wires skills + instruction blocks; `polycheck init --host <host> --scope global` for supported hosts | Per-host installed `SKILL.md` version vs the clone; clone vs origin/main |
| [polycheck](https://github.com/Phhofm/polycheck) | `pipx install/upgrade polycheck` (public PyPI) | `polycheck install -y` for agent-class analyzers; `polycheck verify-tools` smoke test | Installed version vs PyPI latest; `polycheck doctor` readiness; `verify-tools` |

**Versioning:** the bootstrap installs the newest published polycheck and the current skill repo HEAD — no pins. Compatibility rests on two deliberate couplings kept in agreement by hand: `bootstrap.sh`'s path tables mirror the skill's `install.sh` (the candidate-list probing must agree between the two scripts), and the instruction-block markers in `bootstrap.sh` must match `install.sh`'s exactly so uninstall removes exactly what the installer wrote. A change to either coupling lands in both repos together.

---

## Security & Consent Policy

`bootstrap.sh` follows the same consent boundary as `vibecode-skill` and `polycheck`:

- **Installed directly (package managers, reviewable):** `polycheck` via `pipx`, `vibecode-skill` via `git clone`, and `agent`-class analyzers (pipx/npm) only after your confirmation.
- **Agent-runnable on your approval (consent mechanism, not a human-only class):** system-package installs (e.g. Docker via `apt`) — your coding agent can run them after an explicit ask; the package manager and the sudo password prompt are the consent gates. This applies to the agent-guided flow as much as to a manual run.
- **Never agent-executed (printed for you to run):**
  - **Remote install scripts:** `sonarless` uses `curl -sSL https://raw.githubusercontent.com/gitricko/sonarless/main/install.sh | bash` — piping network code into a shell is the one class no agent may run, even on a yes. `bootstrap.sh` prints the command instead.
  - **System binaries without a package-manager path (`shellcheck`, `hadolint`, `actionlint`, `gitleaks` where apt/brew lack them):** `apt` / `brew` / `scoop` hints are surfaced by `polycheck doctor`.

---

## Platform Notes

- **Linux & macOS:** Supported natively. `bootstrap.sh` is verified for stock macOS `bash 3.2` (no associative arrays or GNU-only `sort -V`).
- **Windows:** v1 targets Git Bash or WSL. `pipx`, Docker Desktop, and `shellcheck` via `scoop`/`choco` work inside those shells.
- **Tested on:** Kilo Code VS Code Extension using GLM 5.3 Flash on Ubuntu Budgie.

---

## Verification & Repo Layout

```bash
./bootstrap.sh --dry-run          # preview all 7 steps without side effects
./bootstrap.sh --update --dry-run # preview the 4 update steps
./bootstrap.sh --update           # pull skill, re-sync agents, upgrade polycheck
polycheck verify-tools            # seeded-defect smoke test for installed analyzers
polycheck doctor --json .         # machine-readable readiness + install plan
python3 -m pytest -q tests/       # local dry-run sequencing tests
```

To simulate a completely fresh Ubuntu machine locally using Docker (matching CI's `e2e-container` job):

```bash
docker run --rm --tmpfs /harness/.ruff_cache --tmpfs /harness/.mypy_cache \
  -v "$PWD":/harness -w /harness ubuntu:24.04 bash -c '
  set -e
  apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq git python3 pipx curl
  ./bootstrap.sh kilo --yes
  export PATH="$HOME/.local/bin:$PATH"
  polycheck verify-tools
  "$HOME/.vibecode-harness/vibecode-skill/install.sh" --check
'
```

The `--tmpfs` flags keep the in-container scan's cache writes (`.ruff_cache`, `.mypy_cache`) out of your mounted repo — without them the container's root-owned caches land in your working copy (CI discards its runner, so it doesn't need the flags).

- `bootstrap.sh` — main orchestrator
- `tests/test_bootstrap.py` — dry-run & prerequisite tests (no network)
- `.github/workflows/ci.yml` — shellcheck, unit tests, and Ubuntu container end-to-end bootstrap
