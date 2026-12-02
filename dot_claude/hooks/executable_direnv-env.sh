#!/bin/sh
# Claude's Bash tool never shows a prompt, so direnv's shell hook never fires.
# This line loads the .envrc for each command's starting directory, and the
# chpwd entry reloads it after a cd inside a command (direnv's own zsh hook
# skips non-interactive shells). Registered for SessionStart only: the line
# already runs at the start of every command, wherever it starts.
# The line is pasted after ~/.agent-identity/activate, so an .envrc it loads
# would override the agent identity; re-applying activate after each export
# puts the identity back on top.
# Claude Code gives each hook its own env file in the session's folder and
# keeps the folder when a session resumes, so an older copy of the line can
# sit in this file or a sibling (from an earlier version, or an earlier
# CwdChanged registration). Every copy is dropped before the current one is
# written, so exactly one runs.
[ -n "$CLAUDE_ENV_FILE" ] || exit 0
direnv=$(command -v direnv) || direnv=/opt/homebrew/bin/direnv
[ -x "$direnv" ] || exit 0
case $direnv in *\'*) exit 0 ;; esac
for f in "$CLAUDE_ENV_FILE" "${CLAUDE_ENV_FILE%/*}"/*-hook-*.sh; do
  grep -qsF '_claude_direnv()' "$f" || continue
  sed '/_claude_direnv()/d' "$f" >"$f.tmp" && cat "$f.tmp" >"$f"
  rm -f "$f.tmp"
done
printf '%s\n' "_claude_direnv() { eval \"\$('$direnv' export zsh 2>/dev/null)\"; if [ -r \"\${AGENT_IDENTITY_DIR:-\$HOME/.agent-identity}/activate\" ]; then . \"\${AGENT_IDENTITY_DIR:-\$HOME/.agent-identity}/activate\"; fi; }; _claude_direnv; chpwd_functions+=(_claude_direnv)" >>"$CLAUDE_ENV_FILE"
