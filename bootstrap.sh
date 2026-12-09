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
#   ./bootstrap.sh --update [hosts...] [--dir DIR] [--dry-run]
#     update only: refresh the skill repo, upgrade polycheck, re-sync the
#     skill into the agents that already have it. No init, no analyzer
#     prompts, no smoke test.
set -euo pipefail

VERSION="0.3.5"
HARNESS_DIR="${HOME}/.vibecode-harness"
SKILL_REPO="https://github.com/Phhofm/vibecode-skill.git"

DRY=0
YES=0
UPDATE=0
CHECK_UPDATE=0
HEALTH=0
JSON=0
UNINSTALL=0
HOSTS=()

# Agent hosts: name → directory whose existence marks an installation.
# A case function, not an associative array: macOS still ships bash 3.2,
# which lacks declare -A (vibecode skill §6: verify against the oldest
# bash you claim to support).
_pick_candidate() {
  # $1 = pipe-separated candidate base dirs. First match wins:
  # 1) a candidate whose skills dir already exists (a real install),
  # 2) a candidate whose base dir exists (a configured home),
  # 3) the first candidate. Empty entries (unset env overrides) are
  # skipped. Mirrors install.sh's probing — the two scripts must agree
  # on where agents read their skills (the consistency tests pin it).
  local c cands="$1"
  while [ -n "$cands" ]; do
    c="${cands%%|*}"
    if [ "$c" = "$cands" ]; then cands=""; fi
    cands="${cands#*|}"
    if [ -z "$c" ] || [ ! -d "$c/skills" ]; then continue; fi
    if [ -d "$c/skills" ]; then printf '%s\n' "$c"; return 0; fi
  done
  cands="$1"
  while [ -n "$cands" ]; do
    c="${cands%%|*}"
    if [ "$c" = "$cands" ]; then cands=""; fi
    cands="${cands#*|}"
    if [ -z "$c" ] || [ ! -d "$c" ]; then continue; fi
    if [ -d "$c" ]; then printf '%s\n' "$c"; return 0; fi
  done
  printf '%s\n' "${1%%|*}"
}

host_root() {
  # Candidate lists probed in order — agents live in different
  # locations per machine and distro (kilo at ~/.config/kilo vs
  # ~/.kilo, found live on a real machine 2026-12-02). Per-agent env
  # overrides (KILO_DIR, ...) win over every candidate.
  local base
  case "$1" in
    kilo) base=$(_pick_candidate "${KILO_DIR:+$KILO_DIR|}$HOME/.kilo|$HOME/.config/kilo"); echo "$base" ;;
    claude) base=$(_pick_candidate "${CLAUDE_DIR:+$CLAUDE_DIR|}$HOME/.claude"); echo "$base" ;;
    opencode) base=$(_pick_candidate "${OPENCODE_DIR:+$OPENCODE_DIR|}$HOME/.config/opencode"); echo "$base" ;;
    pi) base=$(_pick_candidate "${PI_DIR:+$PI_DIR|}$HOME/.pi/agent"); echo "$base" ;;
    codex) base=$(_pick_candidate "${CODEX_DIR:+$CODEX_DIR|}$HOME/.codex"); echo "$base" ;;
  esac
}

# Where each host's installed vibecode skill lives (mirrors install.sh's
# target_info). Update mode detects by this, not host_root: an agent dir
# alone does not mean the skill was ever wired there.
skill_dir() {
  case "$1" in
    # codex's skills dir lives independently of its base dir (AGENTS.md
    # at ~/.codex, skills at ~/.agents/skills) — the probing picks the
    # base, the skills path stays fixed.
    codex) echo "$HOME/.agents/skills/vibecode" ;;
    *) echo "$(host_root "$1")/skills/vibecode" ;;
  esac
}

# Marker block delimiters stamped by vibecode-skill/install.sh into the
# agent instruction file. Must match install.sh exactly so uninstall
# removes exactly the block the installer wrote.
MARK_START="# >>> vibecode skill >>>"
MARK_END="# <<< vibecode skill <<<"

# skill_dir|instr_file|root for a host, mirroring install.sh's target_info
# so uninstall targets the exact files the installer wrote.
target_info() {
  local base instr
  base=$(host_root "$1") || return 1
  case "$1" in
    claude) instr="$base/CLAUDE.md" ;;
    *)      instr="$base/AGENTS.md" ;;
  esac
  printf '%s|%s|%s\n' "$(skill_dir "$1")" "$instr" "$base"
}

# The polycheck init artifact files (global scope) for a host, one per
# line; nothing for hosts polycheck does not init. Paths mirror
# polycheck's initializer so uninstall removes exactly what init wrote.
polycheck_artifacts() {
  case "$1" in
    kilo)
      printf '%s\n' "$HOME/.config/kilo/commands/polycheck.md" \
                     "$HOME/.config/kilo/agents/polycheck-reviewer.md" ;;
    opencode)
      printf '%s\n' "$HOME/.config/opencode/commands/polycheck.md" \
                     "$HOME/.config/opencode/agents/polycheck-reviewer.md" ;;
    claude)
      printf '%s\n' "$HOME/.claude/skills/polycheck/SKILL.md" \
                     "$HOME/.claude/agents/polycheck-reviewer.md" ;;
    *) return 0 ;;
  esac
}
ALL_HOSTS=(kilo claude opencode pi codex)

usage() {
  cat <<EOF
vibecode-harness bootstrap v$VERSION

Usage: ./bootstrap.sh [hosts...] [--dir DIR] [--dry-run]
       ./bootstrap.sh --update [hosts...] [--dir DIR] [--dry-run]
       ./bootstrap.sh --health [--dir DIR]

  hosts      any of: ${ALL_HOSTS[*]} (default: auto-detect existing agent dirs)
  --dir DIR  where the repos are cloned (default: $HARNESS_DIR)
  --dry-run  print every step without executing anything
  --yes      answer yes to the agent-installable analyzer install
  --update   refresh only: skill repo + install.sh + polycheck upgrade;
             skips init, analyzer installs, and the smoke test
  --health   read-only check: prerequisites, skill clone sync, per-host
             skill versions, polycheck vs PyPI, analyzer readiness, and
             the verifier smoke test; prints the fix command per gap
  --uninstall [--dry-run]
             remove the vibecode skill (all hosts), the instruction
             blocks, polycheck (pipx) and its init artifacts — asks to
             confirm; --dry-run prints the plan and removes nothing;
             polycheck outputs/baselines are kept
  --json     with --health: emit a machine-readable JSON report instead
             of the human text (same exit codes; stdout is pure JSON)
EOF
}

# In --health --json mode the human output goes silent and every check
# appends a machine-readable record line instead (tab-separated, one
# check per line) — the JSON emitter at the end of run_health turns the
# records into one report.
step() { if [ "$JSON" = "1" ]; then return 0; fi; printf '\n== %s\n' "$*"; }
info() { if [ "$JSON" = "1" ]; then return 0; fi; printf '   %s\n' "$*"; }
warn() { if [ "$JSON" = "1" ]; then return 0; fi; printf '   [warn] %s\n' "$*"; }

record() {
  # Append one TSV record to HEALTH_RECORDS. Multiple args are joined
  # with tabs so call sites stay readable.
  local sep="" f
  for f in "$@"; do
    HEALTH_RECORDS="${HEALTH_RECORDS}${sep}${f}"
    sep=$'\t'
  done
  HEALTH_RECORDS="${HEALTH_RECORDS}"$'\n'
}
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
      --update) UPDATE=1 ;;
      --check-update) CHECK_UPDATE=1 ;;
      --health) HEALTH=1 ;;
    --uninstall) UNINSTALL=1 ;;
      --json) JSON=1 ;;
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
  step "$1"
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
    warn "docker not found - SonarQube (sonarless) stays unavailable until Docker is installed; your coding agent can run the system install with your approval (sudo asks for the password); everything else works"
  fi

  if command -v sonarless >/dev/null 2>&1 \
    || [ -x "${HOME}/.sonarless/sonarless" ]; then
    info "sonarless: found"
  else
    warn "sonarless not found - to add SonarQube to deep scans, install it and re-run bootstrap. The install script below is a remote pipe and is never run by an agent - run it yourself:"
    warn "  curl -sSL https://raw.githubusercontent.com/gitricko/sonarless/main/install.sh | bash"
  fi
}

# --- repos -----------------------------------------------------------------

fetch_repos() {
  step "$1"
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
  step "$1"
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
  step "$1"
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
  step "$1"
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
    names = [m['name'] for m in p['profile_plan']['default']['missing']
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
  # shellcheck disable=SC2086 # deliberate word split: one tool per line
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
  step "$1"
  # verify-tools runs each installed analyzer against a repo with seeded
  # defects - a verifier that silently broke fails here, not in your code.
  # A verifier's own verify-error is REPORTED (the table names it), it
  # does not abort the bootstrap - fix and re-run, or continue with the
  # rest of the fleet.
  run polycheck verify-tools || warn "some verifiers failed verification - see the table above; re-run ./bootstrap.sh after fixing"
}

# --- update ----------------------------------------------------------------

update_hosts() {
  step "$1"
  # Update targets hosts where the skill is already installed — an agent
  # dir without the skill means the full bootstrap never ran there.
  if [ "${#HOSTS[@]}" -eq 0 ]; then
    for h in "${ALL_HOSTS[@]}"; do
      if [ -d "$(skill_dir "$h")" ]; then
        HOSTS+=("$h")
      fi
    done
  fi
  if [ "${#HOSTS[@]}" -eq 0 ]; then
    if [ ! -t 0 ]; then
      die "no installed vibecode skill found and no hosts given - pass one or more of: ${ALL_HOSTS[*]}, or run the full bootstrap to install"
    fi
    info "no installed vibecode skill detected - pick what to update:"
    select pick in "${ALL_HOSTS[@]}" "done"; do
      [ -z "$pick" ] && continue
      [ "$pick" = "done" ] && break
      case " ${HOSTS[*]-} " in *" $pick "*) ;; *) HOSTS+=("$pick") ;; esac
    done
    [ "${#HOSTS[@]}" -gt 0 ] || die "no host selected"
  fi
  info "updating skill on: ${HOSTS[*]}"
  for h in "${HOSTS[@]}"; do
    # install.sh is idempotent: it installs where missing, re-syncs
    # where stale, and rewrites the AGENTS.md version block either way.
    run "$HARNESS_DIR/vibecode-skill/install.sh" "$h"
  done
  # The installer's own report is the verification: per-host version +
  # instruction block, exit 1 when something is stale or missing.
  if [ "$DRY" = "1" ]; then
    info "[dry-run] install.sh --check"
  else
    "$HARNESS_DIR/vibecode-skill/install.sh" --check \
      || warn "check reported a stale or missing host above - re-run ./bootstrap.sh --update"
  fi
}

update_done() {
  step "$1"
  local v
  v=$(awk '/^version:/ {print $2; exit}' "$HARNESS_DIR/vibecode-skill/vibecode/SKILL.md" 2>/dev/null) || v=""
  cat <<EOF

   Updated:
   - vibecode skill: v${v:-unknown} (per-host status in the check table above)
   - polycheck: $(polycheck --version 2>/dev/null | head -1 || echo 'not on PATH yet')

   Re-run ./bootstrap.sh --update any time.
   For a full readiness re-check (init, analyzers, smoke test): ./bootstrap.sh
EOF
}

# --- health ----------------------------------------------------------------

HEALTH_ISSUES=0

hissue() { record issue "$*"; warn "$*"; HEALTH_ISSUES=$((HEALTH_ISSUES + 1)); }

# --- health JSON helpers (pure bash: no python3 dependency) -----------------

jesc() {
  # JSON string escape for the controlled values we record: backslash
  # and double quote. ${var//} replacements are bash 3.2-safe.
  local s="$1"
  s=${s//\\/\\\\}
  s=${s//\"/\\\"}
  printf '%s' "$s"
}

jnull() {
  # JSON value: quoted string, or null when empty.
  if [ -n "$1" ]; then
    printf '"%s"' "$(jesc "$1")"
  else
    printf 'null'
  fi
}

csv_json() {
  # "a,b" -> '"a", "b"'; empty input -> empty output (JSON []).
  local out="" item rest="$1"
  if [ -z "$rest" ]; then
    return 0
  fi
  while :; do
    item=$rest
    case "$rest" in
      *,*) item=${rest%%,*}; rest=${rest#*,} ;;
      *) rest="" ;;
    esac
    out="${out}${out:+, }\"$(jesc "$item")\""
    if [ -z "$rest" ]; then
      break
    fi
  done
  printf '%s' "$out"
}

emit_health_json() {
  # Turn HEALTH_RECORDS (TSV, one check per line) into one JSON object.
  # Fields are split with parameter expansion, not IFS read: consecutive
  # tabs must stay EMPTY fields, and IFS whitespace would collapse them.
  local line kind rest a b c d
  local prereq="" hosts="" issues="" repo_state="absent" repo_version=""
  local pc_installed="" pc_latest="" pc_state="missing" doctor=""
  local verify_state="skipped"
  while IFS= read -r line; do
    if [ -z "$line" ]; then continue; fi
    kind=${line%%$'\t'*}
    rest=${line#*$'\t'}
    a=${rest%%$'\t'*}; rest=${rest#*$'\t'}
    b=${rest%%$'\t'*}; rest=${rest#*$'\t'}
    c=${rest%%$'\t'*}
    d=""
    case "$rest" in
      *$'\t'*) d=${rest#*$'\t'} ;;
    esac
    case "$kind" in
      prereq)
        prereq="${prereq}${prereq:+,}{\"name\": \"$(jesc "$a")\", \"state\": \"$(jesc "$b")\"}"
        ;;
      issue)
        issues="${issues}${issues:+,}{\"message\": \"$(jesc "$a")\"}"
        ;;
      repo)
        repo_state=$a; repo_version=$b
        ;;
      host)
        hosts="${hosts}${hosts:+,}{\"host\": \"$(jesc "$a")\", \"state\": \"$(jesc "$b")\", \"version\": \"$(jesc "$c")\"}"
        ;;
      polycheck)
        pc_installed=$a; pc_latest=$b; pc_state=$c
        ;;
      doctor)
        doctor="{\"ready\": ${a:-0}, \"applicable\": ${b:-0}, \"missing_agent\": [$(csv_json "$c")], \"missing_human\": [$(csv_json "$d")]}"
        ;;
      verify)
        verify_state=$a
        ;;
    esac
  done <<EOF_HEALTH_RECORDS
$HEALTH_RECORDS
EOF_HEALTH_RECORDS

  local ok="true"
  if [ -n "$issues" ]; then ok="false"; fi
  local out
  out="{\"tool\": \"vibecode-harness\", \"version\": \"$(jesc "$VERSION")\", \"ok\": $ok"
  out="$out, \"issues\": [$issues]"
  out="$out, \"prerequisites\": [$prereq]"
  out="$out, \"skill_repo\": {\"state\": \"$(jesc "$repo_state")\", \"version\": $(jnull "$repo_version")}"
  out="$out, \"skill_hosts\": [$hosts]"
  out="$out, \"polycheck\": {\"installed\": $(jnull "$pc_installed"), \"latest\": $(jnull "$pc_latest"), \"state\": \"$(jesc "$pc_state")\"}"
  if [ -n "$doctor" ]; then
    out="$out, \"doctor\": $doctor"
  fi
  out="$out, \"verify_tools\": {\"state\": \"$(jesc "$verify_state")\"}"
  printf '%s\n' "$out}"
}

pypi_latest_version() {
  # Prints the latest PyPI version of polycheck, or nothing when offline.
  curl -s --max-time 10 "https://pypi.org/pypi/polycheck/json" 2>/dev/null \
    | python3 -c 'import json,sys
try:
    print(json.load(sys.stdin)["info"]["version"])
except Exception:
    pass' 2>/dev/null || :
}

version_state() {  # <installed> <latest> -> current | outdated | unknown
  python3 -c 'import sys
def t(s):
    try:
        return tuple(int(x) for x in s.split("."))
    except ValueError:
        return None
i, l = t(sys.argv[1]), t(sys.argv[2])
if i is None or l is None:
    print("unknown")
else:
    print("current" if i >= l else "outdated")' "$1" "$2" || echo unknown
}

skill_version_of() {  # <SKILL.md path> -> version string ("" when absent)
  local v
  v=$(awk '/^version:/ {print $2; exit}' "$1" 2>/dev/null) || v=""
  echo "$v"
}

run_health() {
  # Read-only: reports what is installed/missing/current and prints the
  # exact fix command for every gap. Never installs anything - fixes
  # stay explicit (--update, pipx, polycheck install).
  local installed latest state doc head remote repo_version="" doctor_line="" found_any=0 h iv t
  HEALTH_ISSUES=0
  HEALTH_RECORDS=""

  step "1/6 Prerequisites"
  for t in git python3 pipx; do
    if command -v "$t" >/dev/null 2>&1; then
      info "ok: $t"
      record prereq "$t" ok
    else
      record prereq "$t" missing
      hissue "missing: $t - install via your package manager, then re-run bootstrap"
    fi
  done
  if command -v docker >/dev/null 2>&1; then
    info "ok: docker (SonarQube via sonarless can run)"
    record prereq docker optional_ok
  else
    info "optional: docker not installed - SonarQube deep scans unavailable; everything else works"
    record prereq docker optional_missing
  fi
  if command -v sonarless >/dev/null 2>&1 || [ -x "${HOME}/.sonarless/sonarless" ]; then
    info "ok: sonarless"
    record prereq sonarless optional_ok
  else
    info "optional: sonarless not installed - see DOCS.md to add SonarQube to deep scans"
    record prereq sonarless optional_missing
  fi

  step "2/6 Skill repo clone ($HARNESS_DIR/vibecode-skill)"
  if [ -d "$HARNESS_DIR/vibecode-skill/.git" ]; then
    head=$(git -C "$HARNESS_DIR/vibecode-skill" rev-parse HEAD 2>/dev/null) || head=""
    remote=$(git -C "$HARNESS_DIR/vibecode-skill" ls-remote origin HEAD 2>/dev/null | awk 'NR==1 {print $1}') || remote=""
    repo_version=$(skill_version_of "$HARNESS_DIR/vibecode-skill/vibecode/SKILL.md")
    if [ -n "$head" ] && [ -n "$remote" ]; then
      if [ "$head" = "$remote" ]; then
        info "ok: repo at v${repo_version:-?} (in sync with remote)"
        record repo sync "$repo_version"
      else
        warn "repo is behind the remote - run ./bootstrap.sh --update to pull"
        record repo behind "$repo_version"
      fi
    else
      info "repo found at v${repo_version:-?}; could not reach the remote (offline?)"
      record repo offline "$repo_version"
    fi
  else
    info "no local clone - installed copies are checked directly below; ./bootstrap.sh --update fetches it"
    record repo absent ""
  fi

  step "3/6 Skill installs per host"
  for h in "${ALL_HOSTS[@]}"; do
    iv=$(skill_version_of "$(skill_dir "$h")/SKILL.md")
    [ -z "$iv" ] && continue  # skill never installed on this host
    found_any=1
    if [ -n "$repo_version" ]; then
      if [ "$iv" = "$repo_version" ]; then
        info "ok: $h v$iv ($(skill_dir "$h"))"
        record host "$h" ok "$iv"
      else
        record host "$h" stale "$iv"
        hissue "stale: $h installed v$iv, repo v$repo_version - run ./bootstrap.sh --update"
      fi
    else
      info "$h: installed v$iv (fetch the repo to compare against the latest release)"
      record host "$h" nocompare "$iv"
    fi
  done
  if [ "$found_any" = "0" ]; then
    hissue "no vibecode skill installed on any host - run ./bootstrap.sh to install"
  fi

  step "4/6 polycheck"
  if command -v polycheck >/dev/null 2>&1; then
    installed=$(polycheck --version 2>/dev/null | awk '{print $2}') || installed=""
    latest=$(pypi_latest_version)
    state=$(version_state "${installed:-}" "${latest:-}")
    case "$state" in
      current)
        info "ok: polycheck $installed (latest release)"
        record polycheck "$installed" "$latest" current
        ;;
      outdated)
        record polycheck "$installed" "$latest" outdated
        hissue "polycheck $installed is outdated, latest is $latest - run: pipx upgrade polycheck"
        ;;
      *)
        info "polycheck $installed; could not reach PyPI (offline?) to compare"
        record polycheck "$installed" "$latest" unknown
        ;;
    esac
  else
    record polycheck "" "" missing
    hissue "polycheck not found - run: pipx install polycheck"
  fi

  step "5/6 Analyzer readiness (polycheck doctor)"
  if command -v polycheck >/dev/null 2>&1; then
    doc=$(polycheck doctor --json "$PWD" 2>/dev/null) || doc=""
    if [ -n "$doc" ]; then
      if [ "$JSON" = "1" ]; then
        # JSON mode: one TSV record instead of human text — captured
        # into a variable because a subshell cannot append to ours.
        doctor_line=$(printf '%s' "$doc" | python3 -c 'import json,sys
try:
    plan = json.load(sys.stdin)["profile_plan"]["default"]
    agent = ",".join(m["name"] for m in plan["missing"] if m.get("executor") == "agent")
    human = ",".join(m["name"] for m in plan["missing"] if m.get("executor") != "agent")
    print("doctor\t%s\t%s\t%s\t%s" % (plan["ready"], plan["applicable"], agent, human))
except Exception:
    pass') || doctor_line=""
      else
        printf '%s' "$doc" | python3 -c 'import json,sys
try:
    plan = json.load(sys.stdin)["profile_plan"]["default"]
    print("   ready: %s/%s bundled analyzers" % (plan["ready"], plan["applicable"]))
    agent, human = [], []
    for m in plan["missing"]:
        (agent if m.get("executor") == "agent" else human).append(m["name"])
    if agent:
        print("   fix (agent-installable): polycheck install -y " + " ".join(agent))
    for name in human:
        print("   fix (manual): %s - see the hint in polycheck doctor" % name)
except Exception:
    pass' || :
      fi
      if [ -n "$doctor_line" ]; then record "$doctor_line"; fi
    fi
  else
    info "skipped - polycheck missing (see step 4)"
  fi

  step "6/6 Verifier smoke test (polycheck verify-tools)"
  if command -v polycheck >/dev/null 2>&1; then
    if [ "$DRY" = "1" ]; then
      info "[dry-run] polycheck verify-tools"
      record verify skipped
    elif polycheck verify-tools >/dev/null 2>&1; then
      info "ok: every installed verifier detects its seeded defects"
      record verify ok
    else
      record verify failed
      hissue "polycheck verify-tools failed - run it directly to see the failing table"
    fi
  else
    info "skipped - polycheck missing (see step 4)"
    record verify skipped
  fi

  if [ "$JSON" = "1" ]; then
    # Machine-readable report emitted in pure bash — the report exists
    # exactly for broken machines, so it must not depend on python3
    # (which is itself one of the checked prerequisites).
    emit_health_json
    if [ "$HEALTH_ISSUES" -gt 0 ]; then
      exit 1
    fi
    return 0
  fi

  step "Health summary"
  if [ "$HEALTH_ISSUES" -eq 0 ]; then
    info "all checks passed - the harness is installed, current, and verified"
    info "Next: open a fresh chat window in your project folder and paste as the first message:"
    info "  Load the vibecode skill and start the onboarding."
    info "Phips (the skill's co-developer persona) introduces himself and walks you through"
    info "workspace analysis, the polycheck deep scan offer, and the improvement plan."
    info "If Phips does not answer in the new window, run ./bootstrap.sh --health again."
  else
    info "$HEALTH_ISSUES issue(s) found - fixes suggested above; --health never installs anything"
    exit 1
  fi
}

# --- handoff ---------------------------------------------------------------

handoff() {
  step "$1"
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
   To update later: ./bootstrap.sh --update
EOF
}

# Compare the local clone with origin/main; purely informational.
check_update() {
  if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    info "update check: not a git clone - re-download to update"
    return 0
  fi
  if ! git fetch origin main >/dev/null 2>&1; then
    warn "update check: cannot reach origin (offline?)"
    return 0
  fi
  local behind
  behind=$(git rev-list --count HEAD..origin/main 2>/dev/null) || behind="?"
  if [ "$behind" = "0" ]; then
    info "up to date (v$VERSION)"
  else
    info "behind origin/main by $behind commit(s) - run ./bootstrap.sh --update"
  fi
}

uninstall_stack() {
  # The removal inventory, in order: the pre-push hook FIRST (before
  # the toolchain it calls), then the skill dirs and marker blocks,
  # then the polycheck init artifacts, then polycheck itself. The
  # outputs/baselines are kept (the scan results belong to the user).
  local removed=0
  local plan=""
  plan="${plan}would remove: the polycheck pre-push hook in .git/hooks (this repo), if present\n"
  local h
  for h in kilo claude opencode pi codex; do
    local sd
    sd=$(skill_dir "$h")
    if [ -d "$sd" ]; then
      plan="${plan}would remove: $sd (vibecode skill, $h)\n"
    fi
    local info
    if info=$(target_info "$h" 2>/dev/null); then
      IFS='|' read -r _dir instr _root <<< "$info"
      if [ -f "$instr" ] && grep -qF "$MARK_START" "$instr" 2>/dev/null; then
        plan="${plan}would remove: the vibecode instruction block in $instr\n"
      fi
    fi
    local pf
    while IFS= read -r pf; do
      if [ -f "$pf" ]; then
        plan="${plan}would remove: $pf (polycheck init artifact, $h)\n"
      fi
    done < <(polycheck_artifacts "$h")
  done
  if [ -f ".polycheck.yml" ]; then
    plan="${plan}would remove: .polycheck.yml (polycheck init artifact, this repo)\n"
  fi
  plan="${plan}would run: pipx uninstall polycheck\n"
  plan="${plan}kept: polycheck outputs and baselines (polycheck-reports/, polycheck-baseline*)\n"
  plan="${plan}note: the MCP server entries in kilo.jsonc / opencode.jsonc / .claude.json need manual removal (JSONC editing without python3 is fragile)\n"

  printf '%b' "$plan"
  if [ "$DRY" = "1" ]; then
    info "dry-run: nothing was removed"
    return 0
  fi

  if [ "$YES" = "0" ]; then
    if [ ! -t 0 ]; then
      die "non-interactive uninstall requires --yes"
    fi
    printf 'This removes the vibecode skill, polycheck and their config artifacts. Type "uninstall" to confirm: '
    read -r answer
    if [ "$answer" != "uninstall" ]; then
      echo "aborted - nothing was removed"
      return 1
    fi
  fi

  # 1. the pre-push hook EARLY — before the toolchain it calls.
  if [ -f ".git/hooks/pre-push" ] && grep -q "polycheck" ".git/hooks/pre-push" 2>/dev/null; then
    rm -f .git/hooks/pre-push
    removed=$((removed + 1))
  fi
  # 2. the per-host skill dirs and instruction blocks.
  for h in kilo claude opencode pi codex; do
    local sd
    sd=$(skill_dir "$h")
    if [ -d "$sd" ]; then
      rm -rf "$sd"
      removed=$((removed + 1))
    fi
    local info
    if info=$(target_info "$h" 2>/dev/null); then
      IFS='|' read -r _dir instr _root <<< "$info"
      if [ -f "$instr" ] && grep -qF "$MARK_START" "$instr" 2>/dev/null; then
        if sed --version >/dev/null 2>&1; then
          sed -i "\|${MARK_START}\$|,\|${MARK_END}\$|d" "$instr"
        else
          sed -i '' "\|${MARK_START}\$|,\|${MARK_END}\$|d" "$instr"
        fi
        removed=$((removed + 1))
      fi
    fi
    local pf
    while IFS= read -r pf; do
      if [ -f "$pf" ]; then
        rm -f "$pf"
        removed=$((removed + 1))
      fi
    done < <(polycheck_artifacts "$h")
  done
  info "the MCP server entries in kilo.jsonc / opencode.jsonc / .claude.json need manual removal (JSONC editing without python3 is fragile)"
  # 3. the polycheck init artifacts.
  if [ -f ".polycheck.yml" ]; then
    rm -f .polycheck.yml
    removed=$((removed + 1))
  fi
  # 4. polycheck itself — the toolchain LAST.
  if command -v pipx >/dev/null 2>&1 && command -v polycheck >/dev/null 2>&1; then
    pipx uninstall polycheck >/dev/null 2>&1 || true
    removed=$((removed + 1))
  fi
  echo "uninstalled: $removed item(s). polycheck outputs and baselines were kept."
  return 0
}

main() {
  parse_args "$@"
  if [ "$CHECK_UPDATE" = "1" ]; then
    check_update
    exit $?
  fi
  if [ "$UNINSTALL" = "1" ]; then
    uninstall_stack
    exit $?
  fi
  if [ "$JSON" = "1" ] && [ "$HEALTH" = "0" ]; then
    die "--json requires --health"
  fi
  if [ "$DRY" = "1" ]; then
    info "dry run - no changes will be made"
  fi
  if [ "$HEALTH" = "1" ]; then
    run_health
    return 0
  fi
  if [ "$UPDATE" = "1" ]; then
    require_pipx "1/4 Prerequisites"
    fetch_repos "2/4 Fetching the vibecode skill into $HARNESS_DIR"
    install_polycheck "3/4 polycheck (pipx)"
    update_hosts "4/4 Updating the vibecode skill in your agents"
    update_done "Done - your harness is current"
  else
    require_pipx "1/7 Prerequisites"
    fetch_repos "2/7 Fetching the vibecode skill into $HARNESS_DIR"
    install_polycheck "3/7 Installing polycheck (pipx)"
    resolve_hosts "4/7 Wiring the skill + polycheck into your coding agent(s)"
    install_analyzers "5/7 Installing the agent-installable analyzers"
    verify_stack "6/7 Smoke test: do the verifiers actually work?"
    handoff "7/7 Done - your harness is wired"
  fi
}

main "$@"
