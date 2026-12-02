#!/usr/bin/env bash
# Checks which machines get the tailscale fish files and VS Code as chezmoi's editor, and the cleanup of the tailscale
# completion work machines used to get. Uses a throwaway home: no live config, state or completion.
# Usage: tailscale-and-editor.test.sh [<chezmoi source>]   (default: the one this is in)
set -euo pipefail

src="$(cd "${1:-$(dirname "$0")/..}" && pwd -P)"
tmp="$(mktemp -d)"
tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
status=0
chezmoi=$(command -v chezmoi)

check() {
  if [[ $2 == "$3" ]]; then echo "ok   $1"; else
    echo "FAIL $1: expected '$2', got '$3'"
    status=1
  fi
}

mkdir -p "$tmp/home" "$tmp/bin"
: >"$tmp/empty.toml"
printf '#!/bin/sh\n' >"$tmp/bin/code"
chmod +x "$tmp/bin/code"

# cz <os> <isWSL> <isWork> <chezmoi args...>
cz() {
  local data osrelease=6.1.0-generic
  if [[ $2 == true ]]; then osrelease=5.15.0-microsoft-standard-WSL2; fi
  data=$(printf '{"email":"e@example.com","user":"u","isWork":%s,"isWSL":%s,"agentName":"a","agentEmail":"a@example.com","chezmoi":{"os":"%s","arch":"amd64","homeDir":"%s","kernel":{"osrelease":"%s"}}}' \
    "$3" "$2" "$1" "$tmp/home" "$osrelease")
  shift 3
  "$chezmoi" --config "$tmp/empty.toml" --persistent-state "$tmp/state" --cache "$tmp/cache" -S "$src" -D "$tmp/home" \
    --override-data "$data" "$@"
}

completion=.config/fish/completions/tailscale.fish
function=.config/fish/functions/tailscale.fish
cleanup=.chezmoiscripts/remove-tailscale-completion.sh
tailscale() { cz "$@" managed | grep tailscale | paste -sd ' ' - || true; }
check "Mac: completion and function" "$completion $function" "$(tailscale darwin false false)"
check "Linux: completion" "$completion" "$(tailscale linux false false)"
check "WSL: completion" "$completion" "$(tailscale linux true false)"
check "work Mac: function, and the completion's cleanup" "$cleanup $function" "$(tailscale darwin false true)"
check "work Linux: the completion's cleanup" "$cleanup" "$(tailscale linux false true)"

# editor <os> <isWSL> <PATH>: the config's [edit] table, one line per key
editor() {
  PATH="$3" cz "$1" "$2" false execute-template --init <"$src/.chezmoi.toml.tmpl" |
    awk '/^\[/ { p = ($0 == "[edit]") } p && NF' | sed 's/^ *//' | paste -sd '|' -
}
with_code='[edit]|command = "code"|args = ["--wait"]'
check "darwin with code: VS Code edits" "$with_code" "$(editor darwin false "$tmp/bin:/usr/bin:/bin")"
check "linux with code: VS Code edits" "$with_code" "$(editor linux false "$tmp/bin:/usr/bin:/bin")"
check "WSL with code: VS Code edits" "$with_code" "$(editor linux true "$tmp/bin:/usr/bin:/bin")"
check "linux without code: no [edit], so \$EDITOR" "" "$(editor linux false /usr/bin:/bin)"
check "darwin without code: no [edit], so \$EDITOR" "" "$(editor darwin false /usr/bin:/bin)"

script="$src/.chezmoiscripts/run_once_after_remove-tailscale-completion.sh"
installed="$tmp/home/$completion"
shipped=dot_config/private_fish/completions/tailscale.fish
added=$(git -C "$src" log --diff-filter=A --format=%H -- "$shipped" | tail -1)
mkdir -p "$(dirname "$installed")" "$tmp/no-sha256sum"
ln -s "$(command -v shasum)" "$tmp/no-sha256sum/shasum"
ln -s "$(command -v rm)" "$tmp/no-sha256sum/rm"
exists() { if [[ -e $installed ]]; then echo yes; else echo no; fi; }

git -C "$src" show "$added:$shipped" >"$installed"
HOME="$tmp/home" /bin/sh "$script" >/dev/null || true
check "cleanup: the completion this repo shipped is removed" no "$(exists)"

git -C "$src" show "$added:$shipped" >"$installed"
HOME="$tmp/home" PATH="$tmp/no-sha256sum" /bin/sh "$script" >/dev/null || true
check "cleanup without sha256sum: removed through shasum" no "$(exists)"

echo 'complete -c tailscale -f' >"$installed"
HOME="$tmp/home" /bin/sh "$script" >/dev/null || true
check "cleanup: any other tailscale completion stays" yes "$(exists)"

rm "$installed"
check "cleanup with no completion: the script succeeds" 0 "$(HOME="$tmp/home" /bin/sh "$script" >/dev/null; echo $?)"

exit "$status"
