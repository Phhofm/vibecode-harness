# vibecode-harness Documentation

Detailed reference for `bootstrap.sh`, host wiring, security boundaries, and troubleshooting.

---

## CLI Usage & Flags

```bash
./bootstrap.sh [hosts...] [--dir DIR] [--dry-run] [--yes]
```

| Flag / Arg | Default | Description |
|------------|---------|-------------|
| `hosts...` | Auto-detected | Any of: `kilo`, `claude`, `opencode`, `pi`, `codex`. Auto-detects existing agent directories when omitted; prompts interactively if none exist. |
| `--dir DIR` | `~/.vibecode-harness` | Directory where `vibecode-skill` is cloned/updated. |
| `--dry-run` | Off | Prints every step without modifying files or installing packages. |
| `--yes` | Off | Auto-confirms installing agent-executable analyzers from `polycheck doctor`. |
| `-h`, `--help` | — | Prints usage and exits. |

### The 7 Bootstrap Steps

1. **Prerequisites:** Checks `git`, `python3` (>= 3.10), `pipx`, `docker` (warn if missing), and `sonarless` (warn if missing).
2. **Fetch skill:** Clones `Phhofm/vibecode-skill` into `$HARNESS_DIR/vibecode-skill` (or `git pull --ff-only` if present). Falls back to `gh repo clone` if anonymous clone fails.
3. **Install polycheck:** Runs `pipx install polycheck` (or `pipx upgrade polycheck`), `pipx ensurepath`, and checks `polycheck --version`.
4. **Wire hosts:** Runs `vibecode-skill/install.sh <host>` for each host, and `polycheck init --host <host> --scope global --yes` for hosts with native `polycheck init` support (`kilo`, `claude`, `opencode`).
5. **Install analyzers:** Queries `polycheck doctor --json` for missing `agent`-executable analyzers in the `deep` profile and prompts once (or uses `--yes`) before running `polycheck install -y`.
6. **Smoke test:** Runs `polycheck verify-tools` against synthetic repos with seeded defects to prove installed analyzers catch issues.
7. **Handoff:** Prints next steps (`onboard this repo`) and any remaining human-only setup warnings.

---

## Supported Hosts & Wired Paths

| Host | Detection Dir | `vibecode-skill` Target | `polycheck init` Global Target |
|------|---------------|-------------------------|-------------------------------|
| `kilo` | `~/.kilo` | `~/.kilo/skills/vibecode` + `~/.kilo/AGENTS.md` | `~/.config/kilo/commands/polycheck.md` + `~/.config/kilo/kilo.jsonc` |
| `claude` | `~/.claude` | `~/.claude/skills/vibecode` + `~/.claude/CLAUDE.md` | `~/.claude/skills/polycheck/SKILL.md` + `~/.claude.json` |
| `opencode` | `~/.config/opencode` | `~/.config/opencode/skills/vibecode` + `~/.config/opencode/AGENTS.md` | `~/.config/opencode/commands/polycheck.md` + `~/.config/opencode/opencode.jsonc` |
| `pi` | `~/.pi/agent` | `~/.pi/agent/skills/vibecode` + `~/.pi/agent/AGENTS.md` | *No native `polycheck init` target yet — use `polycheck` CLI directly* |
| `codex` | `~/.codex` | `~/.agents/skills/vibecode` + `~/.codex/AGENTS.md` | *No native `polycheck init` target yet — use `polycheck` CLI directly* |

Other MCP-capable clients (such as Antigravity or Cursor) can point their MCP config at `["polycheck", "mcp"]` and load `vibecode-skill/vibecode/SKILL.md` as a skill/rulebook.

---

## Security & Consent Policy

`bootstrap.sh` follows the same consent boundary as `vibecode-skill` and `polycheck`:

- **Installed directly (package managers, reviewable):** `polycheck` via `pipx`, `vibecode-skill` via `git clone`, and `agent`-class analyzers (pipx/npm) only after your confirmation.
- **Never auto-installed (printed for you to run):**
  - **Docker:** System-level install (`sudo`, OS-specific). Required for SonarQube (`sonarless`) 30+ language deep scans; everything else works without it.
  - **sonarless:** Uses `curl -sSL https://raw.githubusercontent.com/gitricko/sonarless/main/install.sh | bash`. `bootstrap.sh` prints the command rather than piping remote code into a shell.
  - **System binaries (`shellcheck`, `hadolint`, `actionlint`, `gitleaks`):** `apt` / `brew` / `scoop` hints are surfaced by `polycheck doctor`.

---

## Platform Notes

- **Linux & macOS:** Supported natively. `bootstrap.sh` is verified for stock macOS `bash 3.2` (no associative arrays or GNU-only `sort -V`).
- **Windows:** v1 targets Git Bash or WSL. `pipx`, Docker Desktop, and `shellcheck` via `scoop`/`choco` work inside those shells.
- **Tested on:** Kilo Code VS Code Extension using GLM 5.3 Flash on Ubuntu Budgie.

---

## Verification & Repo Layout

```bash
./bootstrap.sh --dry-run          # preview all 7 steps without side effects
polycheck verify-tools            # seeded-defect smoke test for installed analyzers
polycheck doctor --json .         # machine-readable readiness + install plan
python3 -m pytest -q tests/       # local dry-run sequencing tests
```

To simulate a completely fresh Ubuntu machine locally using Docker (matching CI's `e2e-container` job):

```bash
docker run --rm -v "$PWD":/harness -w /harness ubuntu:24.04 bash -c '
  set -e
  apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq git python3 pipx
  ./bootstrap.sh kilo --yes
  export PATH="$HOME/.local/bin:$PATH"
  polycheck verify-tools
'
```

- `bootstrap.sh` — main orchestrator
- `tests/test_bootstrap.py` — dry-run & prerequisite tests (no network)
- `.github/workflows/ci.yml` — shellcheck, unit tests, and Ubuntu container end-to-end bootstrap
