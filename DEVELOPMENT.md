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
- After the first external user run: log their friction here.
