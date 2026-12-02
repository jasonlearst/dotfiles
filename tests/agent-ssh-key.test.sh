#!/usr/bin/env bash
# Checks that a Mac's agent SSH key keeps one name: the agentHost chezmoi init stores, the files that name the key, and
# what agent-setup and agent-whoami do when the key isn't where those files say. Uses a throwaway home and made-up
# answers: no live config, key or identity.
# Usage: agent-ssh-key.test.sh [<chezmoi source>]   (default: the one this is in)
set -euo pipefail

src="$(cd "${1:-$(dirname "$0")/..}" && pwd -P)"
tmp="$(mktemp -d)"
tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
status=0

check() {
  if [[ $2 == "$3" ]]; then echo "ok   $1"; else
    echo "FAIL $1: expected '$2', got '$3'"
    status=1
  fi
}

has() { if grep -qE -- "$1" <<<"$2"; then echo yes; else echo no; fi; }

home="$tmp/home"
ai="$home/.agent-identity"
mkdir -p "$home"
: >"$tmp/empty.toml"

# cz <isWork> <hostname> <extra data> <chezmoi args...>
cz() {
  local data
  data=$(printf '{"email":"e@example.com","user":"u","isWork":%s,"isWSL":false,"agentName":"a","agentEmail":"a@example.com"%s,"chezmoi":{"os":"darwin","arch":"arm64","hostname":"%s","homeDir":"%s"}}' \
    "$1" "$3" "$2" "$home")
  shift 3
  chezmoi --config "$tmp/empty.toml" --persistent-state "$tmp/state" --cache "$tmp/cache" -S "$src" -D "$home" \
    --override-data "$data" "$@"
}

for t in private_readonly_activate private_ssh/private_config private_git/private_config; do
  file="$src/private_dot_agent-identity/$t.tmpl"
  a=$(cz false mac-a ',"agentHost":"kept"' execute-template <"$file")
  b=$(cz false mac-b ',"agentHost":"kept"' execute-template <"$file")
  check "$t: the same under another hostname" "" "$(diff <(echo "$a") <(echo "$b") || true)"
  check "$t: names the agentHost key" yes "$(has '/id_ed25519_agent_kept' "$a")"
  check "$t: without agentHost, says to run chezmoi init" yes \
    "$(has 'run chezmoi init' "$(cz false mac-a '' execute-template <"$file" 2>&1 || true)")"
  check "$t: an agentHost with a space is refused" yes \
    "$(has 'can hold only' "$(cz false mac-a ',"agentHost":"a b"' execute-template <"$file" 2>&1 || true)")"
done

# agent_host <isWork> <hostname> <extra data>: the agentHost line chezmoi init would write
agent_host() {
  cz "$1" "$2" "$3" execute-template --init <"$src/.chezmoi.toml.tmpl" | sed -n 's/^ *agentHost = //p'
}
check "init, no key, no answer yet: the hostname" '"mac-a"' "$(agent_host false mac-a '')"
check "init, an answer already: kept under another hostname" '"kept"' "$(agent_host false mac-b ',"agentHost":"kept"')"
check "init, work Mac: no agentHost" "" "$(agent_host true mac-a '')"
mkdir -p "$ai/ssh"
ssh-keygen -q -t ed25519 -N "" -C test -f "$ai/ssh/id_ed25519_agent_old" </dev/null
check "init, one key on disk: its name" '"old"' "$(agent_host false mac-a '')"
: >"$ai/ssh/id_ed25519_agent_other"
check "init, two keys on disk: the hostname" '"mac-a"' "$(agent_host false mac-a '')"
rm "$ai/ssh/id_ed25519_agent_other"

if [[ $(uname -s) != Darwin ]]; then
  echo "skip agent-setup and agent-whoami: the agent identity is only installed on macOS"
  exit "$status"
fi

# A shell put on the agent identity the way Claude Code is, from the files chezmoi would write for agentHost=new.
render() { cz false mac-a ',"agentHost":"new"' execute-template <"$src/private_dot_agent-identity/$1.tmpl" >"$ai/$2"; }
mkdir -p "$ai/git" "$ai/bin" "$ai/shims"
render private_readonly_activate activate
render private_ssh/private_config ssh/config
render private_git/private_config git/config
install -m 755 "$src/private_dot_agent-identity/private_bin/private_executable_agent-setup" "$ai/bin/agent-setup"
install -m 755 "$src/private_dot_agent-identity/private_bin/private_executable_agent-whoami" "$ai/bin/agent-whoami"
install -m 755 "$src/private_dot_agent-identity/private_shims/private_executable_ssh" "$ai/shims/ssh"
keys() { find "$ai/ssh" -name 'id_ed25519_agent_*' ! -name '*.pub' -exec basename {} \; | sort | paste -sd ' ' -; }
as_agent() { env -i HOME="$home" PATH=/usr/bin:/bin:/usr/sbin:/sbin bash -c '. "$HOME/.agent-identity/activate"; "$@"' bash "$@" 2>&1 || true; }

out=$(as_agent "$ai/bin/agent-setup")
check "agent-setup, a key under another name: makes no second key" id_ed25519_agent_old "$(keys)"
check "agent-setup, a key under another name: names the missing one" yes "$(has "$ai/ssh/id_ed25519_agent_new" "$out")"
check "agent-setup, a key under another name: names the one found" yes "$(has ' id_ed25519_agent_old' "$out")"
check "agent-setup, a key under another name: says how to keep it" yes "$(has 'agentHost = "old"' "$out")"

mv "$ai/ssh/id_ed25519_agent_old" "$ai/ssh/id_ed25519_agent_new"
mv "$ai/ssh/id_ed25519_agent_old.pub" "$ai/ssh/id_ed25519_agent_new.pub"
out=$(as_agent "$ai/bin/agent-setup")
check "agent-setup, the key renamed to agentHost: makes none" no "$(has 'no SSH key made|created SSH key' "$out")"
check "agent-setup, the key renamed to agentHost: reports it" yes "$(has 'ok +SSH key SHA256:' "$out")"

missing="FAIL .*$ai/ssh/id_ed25519_agent_new doesn't exist"
out=$(as_agent "$ai/bin/agent-whoami" github.com)
check "agent-whoami, key present: no FAIL about it" no "$(has "$missing" "$out")"
check "agent-whoami, key present: reports it" yes "$(has "ok +key: $ai/ssh/id_ed25519_agent_new\$" "$out")"
: >"$tmp/personal-key"
out=$(as_agent env AGENT_SSH_KEY="$tmp/personal-key" "$ai/bin/agent-whoami" github.com)
check "agent-whoami, a key outside the agent identity: fails" yes "$(has "FAIL  key $tmp/personal-key is outside $ai" "$out")"
mv "$ai/ssh/id_ed25519_agent_new" "$tmp/moved-away"
out=$(as_agent "$ai/bin/agent-whoami" github.com)
check "agent-whoami, key moved away: AGENT_SSH_KEY fails" yes "$(has "FAIL  key $ai/ssh/id_ed25519_agent_new doesn't exist" "$out")"
check "agent-whoami, key moved away: ssh fails" yes "$(has "FAIL  ssh github.com: $ai/ssh/id_ed25519_agent_new doesn't exist" "$out")"
check "agent-whoami, key moved away: git fails" yes "$(has "FAIL  git → github.com: $ai/ssh/id_ed25519_agent_new doesn't exist" "$out")"

rm "$ai/ssh/id_ed25519_agent_new.pub"
out=$(as_agent "$ai/bin/agent-setup")
check "agent-setup, no key at all: makes the agentHost one" id_ed25519_agent_new "$(keys)"

exit "$status"
