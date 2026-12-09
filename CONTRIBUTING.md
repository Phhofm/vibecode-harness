# Contributing to vibecode-harness

`vibecode-harness` is a thin orchestrator: `bootstrap.sh` chains two standalone tools — [vibecode-skill](https://github.com/Phhofm/vibecode-skill) (the operating rulebook) and [polycheck](https://github.com/Phhofm/polycheck) (the analyzer fleet) — without containing any tool logic itself. Keep that boundary when contributing: behavior belongs in the two sibling repos; this repo only sequences, wires, and verifies them.

## Ground rules

These are the repo's invariants; a PR that breaks one will be asked to change:

- **bash 3.2 compatible.** `bootstrap.sh` must run on macOS stock bash: no associative arrays, no `sort -V`, no bash-4-only parameter expansion.
- **Nothing is piped from the network into a shell.** Repos are git-cloned and reviewable; remote install scripts (e.g. `sonarless`) are printed for the human, never executed by the bootstrap. See DOCS.md "Security & Consent Policy".
- **No new tool logic.** If a fix belongs in the skill or in polycheck, it goes there; this repo calls their documented interfaces (`install.sh`, `polycheck doctor`, `polycheck verify-tools`).
- **Docs are part of the change.** README.md, DOCS.md, and the `DEVELOPMENT.md` log are updated in the same commit as the behavior they describe. `DEVELOPMENT.md` is the single log for progress, decisions, and experiments.
- **Workflow is trunk-based on main** (documented decision, 2026-12-08): every main commit is CI-gated and releasable. Risky or multi-session work uses a `dev/<topic>` branch.

## Local checks

```bash
bash -n bootstrap.sh                 # syntax
shellcheck -S warning bootstrap.sh   # lint (CI gate)
python3 -m pytest -q tests/          # dry-run sequencing tests, no network
```

The test suite runs `bootstrap.sh --dry-run` against hermetic stub homes — it makes no network calls and touches nothing outside `tmp_path`. New behavior gets a failing test first, then the fix.

## Full fresh-machine simulation (matches CI's `e2e-container` job)

```bash
docker run --rm -v "$PWD":/harness -w /harness ubuntu:24.04 bash -c '
  set -e
  apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq git python3 pipx curl
  ./bootstrap.sh kilo --yes
  export PATH="$HOME/.local/bin:$PATH"
  polycheck verify-tools
'
```

## Submitting

1. One logical change per PR; include its tests and doc updates.
2. Check `git log --oneline -5` and match the commit style (imperative one-liner).
3. CI must be green (shellcheck, unit tests, Ubuntu container end-to-end bootstrap with the health gate).

## Reporting issues

Open a GitHub issue with: OS + shell (`bash --version`), agent host(s) in use, the exact command run, and the full output. For install problems, `./bootstrap.sh --health --json` output is the fastest diagnosis.
