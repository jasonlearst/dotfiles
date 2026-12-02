#!/bin/sh
# Claude's Bash tool never shows a prompt, so direnv's shell hook never fires.
# This line loads the .envrc for each command's starting directory, and the
# chpwd entry reloads it after a cd inside a command (direnv's own zsh hook
# skips non-interactive shells).
# The line is pasted after ~/.agent-identity/activate, so an .envrc it loads
# would override the agent identity; re-applying activate after each export
# puts the identity back on top.
[ -n "$CLAUDE_ENV_FILE" ] || exit 0
grep -qs 'direnv export' "$CLAUDE_ENV_FILE" && exit 0
direnv=$(command -v direnv) || direnv=/opt/homebrew/bin/direnv
[ -x "$direnv" ] || exit 0
printf '%s\n' "_claude_direnv() { eval \"\$($direnv export zsh 2>/dev/null)\"; if [ -n \"\${AGENT_IDENTITY_DIR-}\" ]; then . \"\$AGENT_IDENTITY_DIR/activate\"; fi; }; _claude_direnv; chpwd_functions+=(_claude_direnv)" >> "$CLAUDE_ENV_FILE"
