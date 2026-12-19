#!/usr/bin/env bash
# Checks what each kind of machine gets of the owner's private details: the personal hosts, the ssh config and the git
# identity. Uses a throwaway home and made-up answers: no live config, key or repo.
# Usage: private-details.test.sh [<chezmoi source>]   (default: the one this is in)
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

mkdir -p "$tmp/home"
: >"$tmp/empty.toml"

# cz <os> <isWork> <extra data> <chezmoi args...>
cz() {
  local data
  data=$(printf '{"email":"default@example.com","user":"default","isWork":%s,"isWSL":false,"agentName":"a","agentEmail":"a@example.com"%s,"chezmoi":{"os":"%s","arch":"amd64","homeDir":"%s"}}' \
    "$2" "$3" "$1" "$tmp/home")
  shift 3
  chezmoi --config "$tmp/empty.toml" --persistent-state "$tmp/state" --cache "$tmp/cache" -S "$src" -D "$tmp/home" \
    --override-data "$data" "$@"
}

lists() { if grep -qxE "$2" <<<"$1"; then echo yes; else echo no; fi; }

for os in darwin linux; do
  for work in false true; do
    out=$(cz "$os" "$work" "" managed)
    check "no key, $os, isWork=$work: no personal hosts" no "$(lists "$out" '\.ssh/config\.d.*')"
    expected=yes
    if [[ $work == true ]]; then expected=no; fi
    check "$os, isWork=$work: ~/.ssh/config managed: $expected" "$expected" "$(lists "$out" '\.ssh/config')"
  done
done

mkdir -p "$tmp/home/.config/chezmoi"
: >"$tmp/home/.config/chezmoi/key.txt"
check "with the key: the personal hosts are managed" yes "$(lists "$(cz darwin false "" managed)" '\.ssh/config\.d/hosts.*')"
rm -r "$tmp/home/.config"

hosts=$(cz darwin false "" execute-template <"$src/private_dot_ssh/private_config.tmpl" |
  sed -nE 's/^(Host|HostName) //p' | sort -u | paste -sd ' ' -)
check "the plaintext ssh config names no personal host" "* github.com" "$hosts"

answers=',"personalUser":"personal","personalEmail":"personal@example.com"'
cz linux true "$answers" execute-template <"$src/dot_gitconfig.tmpl" >"$tmp/home/.gitconfig"
if [[ -e $src/dot_gitconfig-personal.tmpl ]]; then
  cz linux true "$answers" execute-template <"$src/dot_gitconfig-personal.tmpl" >"$tmp/home/.gitconfig-personal"
fi
identity() {
  local repo
  repo=$(mktemp -d "$tmp/repo.XXXXXX")
  git init -q "$repo"
  git -C "$repo" remote add origin "$1"
  env -u GIT_CONFIG_PARAMETERS -u GIT_CONFIG_COUNT HOME="$tmp/home" GIT_CONFIG_GLOBAL="$tmp/home/.gitconfig" \
    GIT_CONFIG_SYSTEM=/dev/null git -C "$repo" config --get-regexp '^user\.' | awk '{ v[$1] = $2 } END { print v["user.name"], v["user.email"] }'
}
for url in https://github.com/jasonlearst/dotfiles{,.git} git@github.com:jasonlearst/dotfiles{,.git} \
  ssh://git@github.com/jasonlearst/dotfiles{,.git}; do
  check "identity for $url" "personal personal@example.com" "$(identity "$url")"
done
for url in https://github.com/jasonlearst/other.git https://github.com/jasonlearst/dotfiles-old.git \
  https://github.com/someone/dotfiles.git git@github.com:someone/dotfiles.git; do
  check "identity for $url" "default default@example.com" "$(identity "$url")"
done

check "a personal machine: ~/.gitconfig has no include" 0 \
  "$(cz linux false "" execute-template <"$src/dot_gitconfig.tmpl" | grep -c includeIf || true)"
# refused <extra data>: whether a work machine with these answers is told to run chezmoi init, and gets no ~/.gitconfig
refused() {
  local out
  if out=$(cz linux true "$1" execute-template <"$src/dot_gitconfig.tmpl" 2>&1); then echo no; return; fi
  if [[ $out == *"run chezmoi init"* ]]; then echo yes; else echo "failed: $out"; fi
}
check "a work machine with no personal identity is stopped" yes "$(refused '')"
check "a work machine with a blank personal email is stopped" yes "$(refused ',"personalUser":"personal","personalEmail":""')"
check "a work machine with no personal name is stopped" yes "$(refused ',"personalEmail":"personal@example.com"')"
check "a work machine with both isn't" no "$(refused "$answers")"
check "no answer yet: ~/.gitconfig-personal is empty" "" \
  "$([[ ! -e $src/dot_gitconfig-personal.tmpl ]] || cz linux true "" execute-template <"$src/dot_gitconfig-personal.tmpl")"

# `init` would store these, so an answer that shows up was asked for.
asked() {
  cz darwin "$1" "" execute-template --init --promptBool "Is this a work machine?=$1" \
    --promptString 'What is your personal git username=asked,What is your personal git email address=asked@example.com' \
    <"$src/.chezmoi.toml.tmpl" | grep -E '^ *personal(User|Email) ' | tr -d ' "' | paste -sd ' ' - || true
}
check "a work machine is asked for the personal identity" "personalUser=asked personalEmail=asked@example.com" "$(asked true)"
check "other machines aren't" "" "$(asked false)"

exit "$status"
