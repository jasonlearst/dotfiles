#!/usr/bin/env bash
# Checks what dot_claude/modify_settings.json gives ~/.claude/settings.json: the gh allow rules on every machine, the
# tea rules, which name no login, only with the agent identity, the rules that named the agent's login gone,
# autoCompactWindow at 1M tokens, and no change from a second run. Runs the script in throwaway homes, with and without
# the agent identity.
# Usage: claude-settings.test.sh [<chezmoi source>]   (default: the one this is in)
set -euo pipefail

src="$(cd "${1:-$(dirname "$0")/..}" && pwd -P)"
tmp="$(mktemp -d)"
tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
status=0
script="$src/dot_claude/modify_settings.json"

ok() { echo "ok   $*"; }
fail() {
  echo "FAIL $*"
  status=1
}

everywhere=(
  "Bash(gh pr create *)"
  "Bash(gh issue create *)"
)
agent_only=(
  "Bash(tea pulls create *)"
  "Bash(tea issues create *)"
  "Bash(tea api -X POST /repos/*/issues/*/comments -d @-)"
  "Bash(tea api -X PATCH /repos/*/pulls/* *)"
  "Bash(tea api -X POST /repos/*/pulls/*/requested_reviewers -d @-)"
  "Bash(tea api -X PATCH /repos/*/issues/* -d @-)"
)
retired=(
  "Bash(tea api --login claude *)"
  "Bash(tea pulls create --login claude *)"
  "Bash(tea issues create --login claude *)"
  "Bash(tea api --login claude -X POST /repos/*/issues/*/comments -d @-)"
  "Bash(tea api --login claude -X PATCH /repos/*/pulls/* *)"
  "Bash(tea api --login claude -X POST /repos/*/pulls/*/requested_reviewers -d @-)"
  "Bash(tea api --login claude -X PATCH /repos/*/issues/* -d @-)"
)
own="Bash(npm test)"

jq -n --arg own "$own" '$ARGS.positional as $rules | {permissions: {allow: ([$own] + $rules)}}' \
  --args "${everywhere[@]}" "${retired[@]}" >"$tmp/old.json"

# run <home> <input> <output>
run() { HOME="$1" sh "$script" <"$2" >"$3"; }

# has <file> <rule>: whether the allow list holds the rule
has() { jq -e --arg rule "$2" '.permissions.allow | index([$rule]) != null' "$1" >/dev/null; }

mkdir -p "$tmp/plain" "$tmp/agent/.agent-identity"
: >"$tmp/agent/.agent-identity/activate"

for machine in plain agent; do
  case $machine in
  plain)
    label="without the agent identity"
    wanted=("${everywhere[@]}")
    unwanted=("${retired[@]}" "${agent_only[@]}")
    ;;
  agent)
    label="with the agent identity"
    wanted=("${everywhere[@]}" "${agent_only[@]}")
    unwanted=("${retired[@]}")
    ;;
  esac
  home="$tmp/$machine"
  run "$home" "$tmp/old.json" "$home/once.json"
  run "$home" "$home/once.json" "$home/twice.json"

  missing=""
  for rule in "${wanted[@]}"; do has "$home/once.json" "$rule" || missing+=" $rule"; done
  if [[ -z $missing ]]; then ok "$label: the skills' allow rules are added"; else fail "$label: missing$missing"; fi

  left=""
  for rule in "${unwanted[@]}"; do if has "$home/once.json" "$rule"; then left+=" $rule"; fi; done
  if [[ -z $left ]]; then ok "$label: no tea rule it shouldn't have"; else fail "$label: has$left"; fi

  if jq -e '.autoCompactWindow == 1000000' "$home/once.json" >/dev/null; then
    ok "$label: autoCompactWindow is 1M tokens"
  else
    fail "$label: autoCompactWindow is $(jq -c '.autoCompactWindow' "$home/once.json")"
  fi

  if has "$home/once.json" "$own"; then ok "$label: the owner's own rule stays"; else fail "$label: lost $own"; fi

  if jq -e '.permissions.allow | length == (unique | length)' "$home/once.json" >/dev/null; then
    ok "$label: each rule appears once"
  else
    fail "$label: a rule appears more than once"
  fi

  if cmp -s "$home/once.json" "$home/twice.json"; then
    ok "$label: a second run changes nothing"
  else
    fail "$label: a second run changes settings.json"
    diff "$home/once.json" "$home/twice.json" | sed 's/^/     /' || true
  fi
done

empty="$tmp/agent/empty.json"
printf '' | HOME="$tmp/agent" sh "$script" >"$empty"
if has "$empty" "${everywhere[0]}" && has "$empty" "${agent_only[0]}" &&
  jq -e '.autoCompactWindow == 1000000' "$empty" >/dev/null; then
  ok "no settings.json yet: the rules and autoCompactWindow are added"
else
  fail "no settings.json yet: rules or autoCompactWindow missing"
fi

exit "$status"
