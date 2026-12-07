#!/bin/sh
# Pre-commit guard: blocks direct commits on main/master — the skill's
# rule "never work directly on main". Bypass a deliberate exception with
# VIBECODE_ALLOW_MAIN=1. Wire it: cp to .git/hooks/pre-commit + chmod +x
# (or symlink), or run as a harness PreToolUse hook on git-commit commands.
set -u

branch=$(git symbolic-ref --short HEAD 2>/dev/null || true)
case "$branch" in
  main|master)
    # The very first commit has no parent branch to switch to - allow it.
    if ! git rev-parse -q --verify HEAD >/dev/null 2>&1; then exit 0; fi
    if [ "${VIBECODE_ALLOW_MAIN:-0}" = "1" ]; then exit 0; fi
    echo "vibecode: direct commits to $branch are not allowed - create a topic branch first (git checkout -b dev/<topic>)." >&2
    echo "vibecode: deliberate exception? VIBECODE_ALLOW_MAIN=1 git commit ..." >&2
    exit 1
    ;;
esac
exit 0
