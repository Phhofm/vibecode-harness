#!/bin/sh
# Session-start health probe for the vibecode stack. Host-agnostic:
# pass the host as $1 (kilo, claude, opencode, pi, codex). Designed for
# a SessionStart hook or manual runs. Never blocks (always exit 0) —
# it only reports, so a bad probe can never lock a session out.
set -u

host="${1:-}"
[ -n "$host" ] || { echo "vibecode stack: WARN - no host given"; exit 0; }

skill_dir=""
case "$host" in
  kilo)
    for c in "${KILO_DIR:-}/skills/vibecode" "$HOME/.kilo/skills/vibecode" "$HOME/.config/kilo/skills/vibecode"; do
      if [ -n "$c" ] && [ -f "$c/SKILL.md" ]; then skill_dir="$c"; break; fi
    done
    ;;
  claude)   [ -f "$HOME/.claude/skills/vibecode/SKILL.md" ] && skill_dir="$HOME/.claude/skills/vibecode" ;;
  opencode) [ -f "$HOME/.config/opencode/skills/vibecode/SKILL.md" ] && skill_dir="$HOME/.config/opencode/skills/vibecode" ;;
esac

if [ -z "$skill_dir" ]; then
  echo "vibecode stack: WARN - vibecode skill missing for $host; run ./bootstrap.sh --update (or the full bootstrap) to restore it"
  exit 0
fi

ver=$(grep -m1 '^version:' "$skill_dir/SKILL.md" 2>/dev/null | awk '{print $2}')
poly="absent"
command -v polycheck >/dev/null 2>&1 && poly=$(polycheck --version 2>/dev/null | head -1)

echo "vibecode stack: ok (skill ${ver:-unknown} at $skill_dir, polycheck $poly)"
exit 0
