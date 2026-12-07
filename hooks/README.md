# Hooks — deterministic enforcement

Prompt rules are nudges; hooks are guarantees. These scripts enforce the
skill's mechanical rules regardless of what the model decides.

## `session-health.sh <host>`

Reports whether the vibecode skill is installed for a host and whether
polycheck resolves. Non-blocking (always exit 0) — safe as a
SessionStart hook; it closes the "silent partial uninstall" failure
mode where the instruction block survives but the skill files are gone.

## `pre-commit-main-guard.sh`

Blocks direct commits on `main`/`master` (skill §9: never work directly
on main). Deliberate exceptions: `VIBECODE_ALLOW_MAIN=1 git commit ...`.
Works as a real git pre-commit hook in every harness — no host support
needed — or as a PreToolUse hook on git-commit commands.

## Wiring

Git (host-independent, recommended):

```sh
cp hooks/pre-commit-main-guard.sh .git/hooks/pre-commit && chmod +x .git/hooks/pre-commit
```

Claude Code (verified format), global `~/.claude/settings.json`:

```json
{
  "hooks": {
    "SessionStart": [{ "hooks": [{ "type": "command", "command": "/path/to/vibecode-harness/hooks/session-health.sh claude" }] }]
  }
}
```

Other hosts: run the scripts manually or wire per your harness's hook
documentation; the scripts are plain POSIX shell with no dependencies.
JSONC hook configs are user-owned — the bootstrap deliberately does not
edit them (same reason MCP JSONC entries stay manual).
