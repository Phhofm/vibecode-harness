# DEVELOPMENT.md

Single log for progress, decisions, and experiments.

## Current state (2026-11-27, v0.1.0)

Created as the one-command entry point for Philip's coding harness
(user request: "bundle vibecode skill + polycheck into a single harness
coworkers can install and use right away"). Deliberately a thin
orchestrator: no tool logic lives here — bootstrap.sh chains the two
real repos (clone → pipx install polycheck → skill install.sh per host
→ `polycheck init` → `polycheck verify-tools` smoke test → handoff
message pointing at the skill's onboarding flow).

Design decisions:

- **Thin orchestrator, not a monorepo merge** — both tools keep their
  own identity and release cadence; the skill stays standalone
  (vibecode §2) for users who don't want polycheck.
- **No `curl | bash`**: repos are git-cloned and reviewable; sonarless
  and Docker installs are printed for the human (same consent policy as
  polycheck's install layer).
- **bash 3.2 compatible** (macOS stock shell): no `declare -A`, no
  `sort -V` — portability found two real portability bugs during the
  first write (associative arrays, GNU sort -V).
- **Dry-run mode** (`--dry-run`) prints every step without side effects
  — that is also what the local tests pin (no network in unit tests).
- **Windows**: v1 = Git Bash / WSL guidance in the README; a native
  bootstrap.ps1 is backlog.
- **verify-tools as the smoke test** — seeded defects prove each
  installed analyzer actually detects; this is the "quick test that
  everything works" the user asked for, and it already existed.

| Gate | Command | Result |
| --- | --- | --- |
| Syntax | `bash -n bootstrap.sh` | clean |
| Shell | `shellcheck -S warning bootstrap.sh` | CI job (shellcheck not installed locally) |
| Tests | `python3 -m pytest -q tests/` | 4 passed (dry-run, no network) |
| E2E | CI `e2e` job: real bootstrap + verify-tools in ubuntu container | first run at repo creation |

## Open tasks

- Windows `bootstrap.ps1` (native) — backlog until someone actually
  asks for it.
- npm global-prefix fix (the EACCES remediation polycheck prints) could
  be applied by the bootstrap automatically — open question whether
  that crosses the consent line.
- First external user run PROXY (2026-11-30): a full-fleet scan on
  Philip's real monorepo (ionic-vue-new, client/server/landingpage).
  Friction found: a repo with committed log folders (e.g. `ai/`) needs
  a per-repo `.markdownlint-cli2.jsonc` excludes file — nothing in the
  bootstrap or --health mentions it, and without it the first
  markdownlint run floods (104k findings). Done — the README's
  post-install notes should say "committed log/generated folders want
  a markdownlint excludes file".

Post-build discovery (first CI run): **vibecode-skill is a private
repo** — anonymous clone fails, which the first e2e hit immediately.
Design consequence, actually an improvement: the bootstrap clones only
the skill (polycheck installs from public PyPI; `polycheck init` comes
from the installed binary, so the polycheck clone was never needed).
The fallback chain is git clone → authenticated `gh repo clone` → clear
error naming `gh auth login`. CI e2e skips cleanly without a
`HARNESS_PAT` secret and runs the full bootstrap once the secret exists.
(2026-12-09 correction: **both sibling repos are public now** — verified
`private: false` for vibecode-skill and polycheck via the GitHub API.
The `gh` fallback stays as defense-in-depth for rate limits and
transient clone failures, not privacy. The README's "with gh fallback
if private" wording was updated in the same pass.)

## Current state (2026-11-30, v0.3.1)

Fourth session (agentic improvement batch, user-authorized: "improve
this whole vibecode stack" for coworker recommendability). Two items
shipped:

- **`--health --json`** (agent consumption, mirrors polycheck's
  `doctor --json` philosophy): same six checks, same exit codes; stdout
  is pure JSON (`ok`, `issues[]`, `prerequisites[]`, `skill_repo`,
  `skill_hosts[]`, `polycheck{installed,latest,state}`, `doctor`
  (ready/applicable/missing split by executor — only present when
  polycheck ran), `verify_tools`). Design discovery: the report exists
  exactly for broken machines, so the emitter is **pure bash** (jesc/
  csv_json + parameter-expansion field splitting, no IFS collapsing of
  empty TSV fields) — verified in a real `bash:3.2` container where the
  JSON still renders with every prerequisite honestly missing. 17
  tests (4 new), shellcheck clean.
- Version bump to v0.3.1. polycheck 0.3.23 released the same session
  (markdownlint-cli2 + lychee adapters) — the harness consumes it via
  `--update`/`pipx upgrade`.
- **CI release gate**: the e2e-container fresh-machine simulation now
  ends with `./bootstrap.sh --health --json` parsed by the new
  `scripts/health_gate.py` — `ok: true` or the job fails. Verified
  locally in the real ubuntu:24.04 container before push
  (HEALTH-JSON-GATE-PASSED + HARNESS-CONTAINER-TEST-PASSED); `curl`
  joined the container deps so the PyPI comparison inside the gate is
  real.

| Gate | Command | Result |
| --- | --- | --- |
| Tests | `pytest -q tests/` | 17 passed (4 new --health --json) |
| Shell | `shellcheck -S warning bootstrap.sh` | clean |
| Portability | `bash:3.2` docker: `--health --json` | valid JSON, honest missing-prereq report |
| E2E | local ubuntu:24.04 container, full bootstrap + health gate | both gate markers passed |

## Open tasks (2026-11-30, post-session)

- Windows `bootstrap.ps1` (native) — backlog until someone actually
  asks for it.
- npm global-prefix fix (the EACCES remediation polycheck prints) could
  be applied by the bootstrap automatically — open question whether
  that crosses the consent line.
- After the first external user run: log their friction here.

## Current state (2026-11-30, v0.3.0)

Second live session (Kilo CLI, user-driven): the harness gained the two
lifecycle commands it was missing, and the consent policy got sharper.

- **`--update` (4 steps):** pull/re-clone the skill repo, `pipx upgrade
  polycheck`, re-sync `install.sh` into every host that already has the
  skill (detected by installed skill dir, not bare agent dir), end with
  the installer's `--check` report. Skips init/analyzers/smoke-test —
  those are install-time steps.
- **`--health` (6 steps, read-only):** prerequisites, skill-clone sync
  vs remote, per-host installed skill version vs repo version, polycheck
  vs PyPI latest, `polycheck doctor` readiness with per-gap fix
  commands, `polycheck verify-tools` smoke test. Never installs; prints
  the exact fix command per gap; exit 1 when something needs attention.
- **Consent-policy wording aligned with vibecode v2.17:** package
  installs are agent-runnable on the user's approval (sudo prompt is
  the consent gate); remote install scripts (`sonarless`) stay
  print-only — the one class no agent pipes.
- **Live finding:** installed skill was stale (2.12 vs repo 2.16) on
  all four hosts and `~/.vibecode-harness` didn't exist — both fixed in
  session; `--health` now reports all-green on this machine.
- **Local env note:** a broken user-site `langsmith` (missing
  `requests-toolbelt`) crashed every pytest run at collection; fixed by
  installing the declared dep user-level. Unrelated to this repo, but
  the repair loop is now codified in the skill (v2.17 §6).

| Gate | Command | Result |
| --- | --- | --- |
| Tests | `pytest -q tests/` | 12 passed (3 new --update, 3 new --health) |
| Shell | `shellcheck bootstrap.sh` | clean (incl. pre-existing SC2086 note now directive'd) |
| E2E | real `--update` + real `--health` on this machine | all green, exit 0 |

## Open tasks

- Windows `bootstrap.ps1` (native) — backlog until someone actually
  asks for it.
- npm global-prefix fix (the EACCES remediation polycheck prints) could
  be applied by the bootstrap automatically — open question whether
  that crosses the consent line.
- After the first external user run: log their friction here.
- `--health --json` output for agent consumption (mirrors polycheck's
  doctor --json philosophy) — proposed 2026-11-30, not started.
- CI: run `--health` inside the e2e container after bootstrap
  (dogfood the health check as a release gate).

## 2026-12-07 — session: enforcement + resilience (0.3.3 → 0.3.4)

Shipped this session:
- The external-plan fixes landed (a4051e5): uninstall now defines target_info/MARK_*
  (was the root cause of 4 red tests), install_analyzers reads doctor's `default`
  profile (was `deep` — a silent no-op), BSD-safe sed, non-TTY --uninstall guard,
  LICENSE (MIT), README badge synced.
- 0.3.3: `--check-update` (informational behind-check vs origin/main); uninstall removes
  polycheck init artifacts (workflow + reviewer-agent files, paths mirrored from
  polycheck's initializer; JSONC MCP entries stay manual by design).
- 0.3.4: `hooks/` — the deterministic enforcement layer. session-health.sh <host>
  (non-blocking session-start probe; closes the "instruction block without skill files"
  failure mode) + pre-commit-main-guard.sh (blocks direct main/master commits, allows
  the initial commit, VIBECODE_ALLOW_MAIN=1 bypass; works as a plain git hook in every
  harness). tests/test_hooks.py (7 tests; the initial-commit edge was caught by tests
  and is now correct guard behavior). 31/31 locally, CI green.
- CI drift fix: the runner image now ships root-owned /opt/pipx (pipx 1.19 refuses to
  write there) — e2e job pins PIPX_HOME/PIPX_BIN_DIR to user-owned paths.
- Health check caught the real-machine state: the vibecode skill had vanished from all
  four hosts while both global instruction blocks survived (silent partial removal).
  Full bootstrap restored it: kilo/claude/opencode/codex all ok, skill_repo synced 2.30.
  Cause undetermined (uninstall tests are exonerated — hermetic tmp homes; no uninstall
  in bash history). The session-health hook exists precisely to make this visible.

Open queue (next session):
1. Release polish: CONTRIBUTING.md + CODE_OF_CONDUCT.md, DEVELOPMENT.md private-repo
   claim fix, DOCS.md cross-repo dependency section, MCP-cleanup plan-note wording
   check, e2e-container verify-tools + install.sh --check steps.
   — DONE 2026-12-09, session block at the end of this file.
2. Then the harness is Reddit-ready.
   — DONE 2026-12-09 (session block at the end of this file).

Done since this block was written:
- The free-LLM external review ran (via Kilo Auto, not Neon 4) and was triaged
  against the code: 7/10 claims real — the false-clean adapter class fixed and
  released as polycheck 0.3.35 (363 tests, PyPI published, CI green); 3 rejected
  with reasons (POSIX \cREc sed syntax misread as GNU alternation; gitleaks seed
  empirically green; tomli already declared). Full triage log in
  polycheck/DEVELOPMENT.md 2026-12-08.

Decisions:
- Branch model (2026-12-08): trunk-based on main for all three repos — solo
  maintainer, every main commit is released and CI-gated, so main is always
  releasable by construction. dev/<topic> branches only for risky or multi-session
  work. The hooks/pre-commit-main-guard.sh stays an agent-facing rule for USER
  repos, not wired in our own repos (the skill's §9 "unless the user explicitly
  overrides" — this workflow is that override).

Handoff prompt for the next window: "Please make sure that the vibecode skill is loaded
and active. Read DEVELOPMENT.md and continue with the open queue, step 1."
- Context-rot countermeasure adopted stack-wide: the handoff protocol lives as skill §10 (v2.31); the decision log is in vibecode-skill/DEVELOPMENT.md (canonical — the rule lives there). This session itself ended via that protocol.

## 2026-12-09 — session: release polish (0.3.4 → 0.3.5)

Open-queue step 1 shipped; step 2 (Reddit-ready) is next.

- **CONTRIBUTING.md + CODE_OF_CONDUCT.md**: short and tailored, not boilerplate —
  the repo's real invariants (bash 3.2, no `curl | bash`, thin-orchestrator boundary,
  trunk-based main, docs-in-same-commit), the hermetic test setup, the CI-mirror
  docker command. CoC adapted from Contributor Covenant in spirit for a
  single-maintainer project.
- **Private-repo claim fixed**: both sibling repos verified public (GitHub API,
  `private: false`, 2026-12-09). Correction appended to the 2026-11-27 discovery
  block; README's "with gh fallback if private" reworded to "when an anonymous
  clone fails". The `gh` fallback stays as defense-in-depth for rate limits and
  transient failures, not privacy.
- **DOCS.md cross-repo dependency section**: the two dependencies with their
  sources, install-time steps, and what `--health` verifies for each; no pins
  (newest polycheck, skill HEAD); the two kept-in-agreement couplings named
  (path tables, instruction-block markers). Wording softened where it
  overclaimed: "consistency-tested between the two scripts" → "kept in
  agreement by hand" — no cross-repo consistency test exists; a path-table
  comparison test is a candidate guardrail, deferred (the skill repo is not
  present in this repo's CI).
- **MCP-cleanup plan note (test-first)**: `--uninstall --dry-run` now states
  the manual MCP JSONC cleanup (`kilo.jsonc / opencode.jsonc / .claude.json`)
  in the plan itself — previously the note only printed during the real run,
  so the preview and the execution disagreed. New failing test first, plan
  line added, suite green.
- **e2e-container gate extended**: after the health gate, the container also
  runs `polycheck verify-tools` (non-gating, same wording as the `e2e` job —
  missing npm analyzers are expected in a bare container) and
  `install.sh --check` (gating: a fresh bootstrap must report green). DOCS.md's
  local docker sim mirrors both steps.
- **Version bump 0.3.5** + README badge + a new consistency test pinning
  `VERSION` ↔ badge (two-place fact, guarded mechanically per skill §3).

| Gate | Command | Result |
| --- | --- | --- |
| Tests | `pytest -q tests/` | 33 passed (2 new: plan note, version pin) |
| Shell | `shellcheck -S warning bootstrap.sh`, `bash -n` | clean |
| E2E | local ubuntu:24.04 container, exact CI-mirror script (2m24s) | HARNESS-CONTAINER-TEST-PASSED + HEALTH-JSON-GATE-PASSED; verify-tools exited 0 with zero warnings (npm-based analyzers honestly "skipped", vulture/zizmor detected their seeds); `install.sh --check`: "kilo: v2.34, block yes - OK" |

## 2026-12-09 — session: Reddit-readiness pass (queue step 2)

- **The load-bearing stat was wrong.** The README cited "erosion rises in
  77% of agent trajectories even while tests stay green" — 77% (and
  polycheck's 75.5%) appear nowhere in SlopCodeBench. Verified against the
  full paper text (arXiv HTML, 2603.24755): **erosion rises in 80% of
  trajectories, verbosity in 89.8%** (contribution list); no agent solved
  any problem end-to-end (abstract). Likely origin of the misread: Table 1's
  per-agent erosion index for Opus 4.6 (0.774±0.132), the highest in the
  table. Both READMEs now cite the verified numbers (polycheck fixed in its
  own repo, 4c7ec3d); the unsupported "even while tests stay green" framing
  was dropped everywhere — the paper's degradation metrics are
  trajectory-level and separate from its test-pass-rate columns.
- **Link sweep:** all 8 external links return 200; the arXiv ID's page
  title verified as "SlopCodeBench: Benchmarking How Coding Agents Degrade
  Over Long-Horizon Iterative Tasks".
- **"28-analyzer" claim verified** against polycheck's own README ("28
  bundled analyzers").
- **Repo metadata gap:** the GitHub About description and topics are empty
  — the first thing a Reddit visitor sees after the click. `gh repo edit`
  failed with HTTP 403 (the stored token lacks repo-admin scope); the
  ready-made description + topics text goes to the user for the 30-second
  UI fix or an administration:write token.
- **Local sim hygiene (real fix):** running the DOCS docker sim could leave
  root-owned `.ruff_cache`/`.mypy_cache` in the mounted repo (this machine
  carried two root-owned pairs from Nov 30 + today, which broke any
  in-repo polycheck run). Fix verified by probe: `--tmpfs` flags over both
  cache paths keep container writes out of the host — container wrote,
  host listing unchanged. Cleanup for existing litter:
  `sudo rm -rf .ruff_cache .mypy_cache`.
- **Mechanical sweep:** full pr-profile run on a disposable copy (the
  root-owned caches block in-place runs): every applicable tool ran,
  0 findings after filtering.

| Gate | Command | Result |
| --- | --- | --- |
| Links | curl status check, 8 external URLs | all 200 |
| Claims | arXiv full-text grep; polycheck README cross-check | 80% / 89.8% verified; "28" matches |
| Scan | `polycheck run (copy) --profile pr` | all applicable tools, 0 findings |
| tmpfs probe | container write vs host listing | HOST-UNCHANGED |
| CI | push → run on main | green (shell, e2e, e2e-container) |
