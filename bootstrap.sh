#!/usr/bin/env bash
# vibecode-harness bootstrap — one command for Philip Hofmann's coding
# harness: the vibecode skill (operating rulebook + repo onboarding)
# and polycheck (static-analysis verifier fleet), wired into the
# user's MCP-capable coding agent.
#
# Security stance (same rule as the tools it installs): nothing is
# piped from the network into a shell — the repos are cloned and
# reviewable, remote installers (sonarless) are printed for the human
# to run, Docker is never installed by this script. Package-manager
# installs (pipx) run directly because the user invoked this script
# deliberately.
#
# Usage:
#   ./bootstrap.sh [hosts...] [--dir DIR] [--dry-run]
#   hosts: kilo claude opencode pi codex (default: auto-detect, else prompt)
set -euo pipefail

VERSION="0.1.0"
HARNESS_DIR="${HOME}/.vibecode-harness"
SKILL_REPO="https://github.com/Phhofm/vibecode-skill.git"

DRY=0
YES=0
HOSTS=()

# Agent hosts: name → directory whose existence marks an installation.
# A case function, not an associative array: macOS still ships bash 3.2,
# which lacks declare -A (vibecode skill §6: verify against the oldest
# bash you claim to support).
host_root() {
  case "$1" in
    kilo) echo "$HOME/.kilo" ;;
    claude) echo "$HOME/.claude" ;;
    opencode) echo "$HOME/.config/opencode" ;;
    pi) echo "$HOME/.pi/agent" ;;
    codex) echo "$HOME/.codex" ;;
  esac
}
ALL_HOSTS=(kilo claude opencode pi codex)

usage() {
  cat <<EOF
vibecode-harness bootstrap v$VERSION

Usage: ./bootstrap.sh [hosts...] [--dir DIR] [--dry-run]

  hosts      any of: ${ALL_HOSTS[*]} (default: auto-detect existing agent dirs)
  --dir DIR  where the repos are cloned (default: $HARNESS_DIR)
  --dry-run  print every step without executing anything
  --yes      answer yes to the agent-installable analyzer install
EOF
}

step() { printf '\n== %s\n' "$*"; }
info() { printf '   %s\n' "$*"; }
warn() { printf '   [warn] %s\n' "$*"; }
die() { printf '   [error] %s\n' "$*" >&2; exit 1; }

run() {
  if [ "$DRY" = "1" ]; then
    info "[dry-run] $*"
  else
    "$@"
  fi
}

parse_args() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --dry-run) DRY=1 ;;
      --yes) YES=1 ;;
      --dir) shift; HARNESS_DIR="${1:?--dir needs a value}" ;;
      --version) echo "vibecode-harness $VERSION"; exit 0 ;;
      -h|--help) usage; exit 0 ;;
      *)
        case " ${ALL_HOSTS[*]} " in
          *" $1 "*) HOSTS+=("$1") ;;
          *) die "unknown argument or host: $1 (see --help)" ;;
        esac
        ;;
    esac
    shift
  done
}

# --- prerequisites ---------------------------------------------------------

require_pipx() {
  step "1/7 Prerequisites"
  have() { command -v "$1" >/dev/null 2>&1; }

  have git || die "git is required - install it via your package manager, then re-run"
  info "git: $(git --version | head -1)"

  have python3 || die "python3 is required (>= 3.10)"
  info "python3: $(python3 --version 2>&1 | head -1)"

  if ! have pipx; then
    # Keep this a human step: pipx installation is OS-specific and we do
    # not pipe install scripts (same policy as the tools below).
    cat >&2 <<'EOF'
   [error] pipx is required but not installed. Install it, then re-run:
     Debian/Ubuntu:  sudo apt install pipx && pipx ensurepath
     Fedora:         sudo dnf install pipx && pipx ensurepath
     macOS (brew):   brew install pipx && pipx ensurepath
     Arch:           sudo pacman -S python-pipx && pipx ensurepath
   Or run this bootstrap from inside your coding agent and let it help.
EOF
    exit 1
  fi
  info "pipx: $(pipx --version 2>&1 | head -1)"

  if have docker; then
    info "docker: present (SonarQube via sonarless can run)"
  else
    warn "docker not found - SonarQube (sonarless) stays unavailable until you install Docker; everything else works"
  fi

  if command -v sonarless >/dev/null 2>&1 \
    || [ -x "${HOME}/.sonarless/sonarless" ]; then
    info "sonarless: found"
  else
    warn "sonarless not found - to add SonarQube to deep scans, run this yourself and re-run bootstrap:"
    warn "  curl -sSL https://raw.githubusercontent.com/gitricko/sonarless/main/install.sh | bash"
  fi
}

# --- repos -----------------------------------------------------------------

fetch_repos() {
  step "2/7 Fetching the vibecode skill into $HARNESS_DIR"
  # polycheck itself installs from public PyPI (step 3) — no clone needed;
  # `polycheck init` comes from the installed binary.
  run mkdir -p "$HARNESS_DIR"
  name=vibecode-skill
  if [ -d "$HARNESS_DIR/$name/.git" ]; then
    run git -C "$HARNESS_DIR/$name" pull --ff-only
  elif run git clone --depth 1 "$SKILL_REPO" "$HARNESS_DIR/$name"; then
    : # anonymous clone worked (public repo)
  elif command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
    # Private repo: gh's authenticated clone works where anonymous git
    # cannot. Same consent class as the repos it already accesses.
    info "anonymous clone failed - falling back to authenticated gh clone"
    run gh repo clone Phhofm/vibecode-skill "$HARNESS_DIR/$name" -- --depth 1
  else
    die "could not clone $SKILL_REPO (private?) - run 'gh auth login' or get repository access, then re-run"
  fi
}

# --- polycheck -------------------------------------------------------------

install_polycheck() {
  step "3/7 Installing polycheck (pipx)"
  # No version math here: `pipx upgrade` is idempotent and skips the
  # GNU-sort -V dependency (BSD sort on macOS lacks it).
  if command -v polycheck >/dev/null 2>&1; then
    info "polycheck $(polycheck --version 2>/dev/null | head -1) found - upgrading to latest"
    run pipx upgrade polycheck
  else
    run pipx install polycheck
  fi
  # Fresh machines: pipx installs apps to ~/.local/bin, which is not on
  # this shell's PATH until ensurepath + relogin. The bootstrap needs
  # polycheck immediately (steps 4-6), and the user's future shells
  # need ensurepath.
  export PATH="$HOME/.local/bin:$PATH"
  run pipx ensurepath
  run polycheck --version
}

# --- hosts -----------------------------------------------------------------

resolve_hosts() {
  step "4/7 Wiring the skill + polycheck into your coding agent(s)"
  if [ "${#HOSTS[@]}" -eq 0 ]; then
    for h in "${ALL_HOSTS[@]}"; do
      # if-form, not `&&`: a failing test as the loop body's last
      # statement would trip `set -e` via the for loop's status.
      if [ -d "$(host_root "$h")" ]; then
        HOSTS+=("$h")
      fi
    done
  fi
  if [ "${#HOSTS[@]}" -eq 0 ]; then
    if [ ! -t 0 ]; then
      die "no agent dirs detected and no hosts given - pass one or more of: ${ALL_HOSTS[*]}"
    fi
    info "no existing agent directories detected - pick what to wire:"
    select pick in "${ALL_HOSTS[@]}" "done"; do
      [ -z "$pick" ] && continue
      [ "$pick" = "done" ] && break
      case " ${HOSTS[*]-} " in *" $pick "*) ;; *) HOSTS+=("$pick") ;; esac
    done
    [ "${#HOSTS[@]}" -gt 0 ] || die "no host selected"
  fi
  info "wiring: ${HOSTS[*]}"

  for h in "${HOSTS[@]}"; do
    run "$HARNESS_DIR/vibecode-skill/install.sh" "$h"
    case "$h" in
      kilo|claude|opencode)
        run polycheck init --host "$h" --scope global --yes
        ;;
      *)
        info "$h: vibecode skill wired; polycheck init has no native '$h' target yet (use polycheck CLI or generic MCP config)"
        ;;
    esac
  done
}

# --- smoke test ------------------------------------------------------------

install_analyzers() {
  step "5/7 Installing the agent-installable analyzers"
  if [ "$DRY" = "1" ]; then
    info "[dry-run] polycheck install (agent-executable analyzers, per the doctor plan)"
    return
  fi
  # Consent gate: this is THE one yes that mass-installs. Only
  # agent-executable tools (pipx/npm class) go here — Docker, sonarless
  # and shellcheck stay human-executed (see the warnings from step 1).
  local plan
  plan=$(polycheck doctor --json "$PWD" 2>/dev/null | python3 -c "
import json, sys
try:
    p = json.load(sys.stdin)
    names = [m['name'] for m in p['profile_plan']['deep']['missing']
             if m['executor'] == 'agent']
    print(' '.join(names))
except Exception:
    print('')
") || plan=""
  if [ -z "$plan" ]; then
    info "nothing to auto-install (human-executable steps remain above)"
    return
  fi
  local count
  count=$(printf '%s\n' $plan | wc -l)
  if [ "$YES" = "1" ]; then
    info "--yes: installing $count analyzers ($plan)"
  elif [ -t 0 ]; then
    printf '   Install %s analyzers now (%s)? [Y/n] ' "$count" "$plan"
    read -r answer
    case "$answer" in
      n|N|no)
        info "skipped - your agent can install them later via the guided flow"
        return
        ;;
    esac
  else
    info "non-interactive session - install them later: polycheck install $plan"
    return
  fi
  # Deliberate word split into tool names; -y because the bootstrap's
  # own prompt above was the consent gate.
  # Partial failures are tolerated: polycheck exits 1 when any install
  # fails (e.g. an analyzer without a wheel for this Python), and the
  # doctor plan remains the truth - a re-run retries only the missing.
  # shellcheck disable=SC2086
  run polycheck install -y $plan || warn "some analyzer installs failed - a re-run retries only the missing ones"
}

verify_stack() {
  step "6/7 Smoke test: do the verifiers actually work?"
  # verify-tools runs each installed analyzer against a repo with seeded
  # defects - a verifier that silently broke fails here, not in your code.
  # A verifier's own verify-error is REPORTED (the table names it), it
  # does not abort the bootstrap - fix and re-run, or continue with the
  # rest of the fleet.
  run polycheck verify-tools || warn "some verifiers failed verification - see the table above; re-run ./bootstrap.sh after fixing"
}

# --- handoff ---------------------------------------------------------------

handoff() {
  step "7/7 Done - your harness is wired"
  cat <<EOF

   What you have now:
   - vibecode skill: operating rulebook + repo onboarding, loaded by your agent
   - polycheck: lint/type/security/dead-code/secrets/SonarQube fleet + MCP server

   Start using it:
   1. Open your coding agent in any project.
   2. Say:  onboard this repo
      The skill runs the polycheck deep scan, analyzes structure, tests,
      and docs, then proposes an improvement plan (nothing fixed silently).
   3. Missing analyzers? Your agent will show the profile plan with
      agent-executable and human-executable installs - nothing installs
      without your approval.

   Not installed yet (human steps): see the warnings above.
   Re-run ./bootstrap.sh any time to update everything.
EOF
}

main() {
  parse_args "$@"
  if [ "$DRY" = "1" ]; then
    info "dry run - no changes will be made"
  fi
  require_pipx
  fetch_repos
  install_polycheck
  resolve_hosts
  install_analyzers
  verify_stack
  handoff
}

main "$@"
