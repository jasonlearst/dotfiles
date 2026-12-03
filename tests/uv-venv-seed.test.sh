#!/usr/bin/env bash
# Checks that each kind of machine ./check renders gets UV_VENV_SEED=1 from fish's config.fish, outside the
# interactive block, and from ~/.profile, ahead of ~/.profile.local, and that the agent-identity block stays last in
# config.fish. Sources each render in a throwaway home with an empty environment.
# Usage: uv-venv-seed.test.sh [<chezmoi source>]   (default: the one this is in)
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

: >"$tmp/empty.toml"

# cz <home> <os> <arch> <isWork> <isWSL> <chezmoi args...>
cz() {
  local data release="" kernel=6.8.0-generic
  if [[ $2 == linux ]]; then release=',"osRelease":{"id":"ubuntu","idLike":"debian"}'; fi
  if [[ $5 == true ]]; then kernel=5.15.167.4-microsoft-standard-WSL2; fi
  data=$(printf '{"email":"e@example.com","user":"u","isWork":%s,"isWSL":%s,"agentName":"a","agentEmail":"a@example.com","chezmoi":{"os":"%s","arch":"%s","homeDir":"%s"%s,"kernel":{"osrelease":"%s"}}}' \
    "$4" "$5" "$2" "$3" "$1" "$release" "$kernel")
  shift 5
  chezmoi --config "$tmp/empty.toml" --persistent-state "$tmp/state" --cache "$tmp/cache" -S "$src" -D "$1" \
    --override-data "$data" "$@"
}

# name, os, arch, isWork, isWSL: the machines ./check renders
machines='mac darwin arm64 false false
work-mac darwin arm64 true false
linux linux amd64 false false
linux-arm64 linux arm64 false false
wsl linux amd64 false true
work-linux linux amd64 true false'

while read -r m os arch work wsl; do
  home="$tmp/$m"
  mkdir -p "$home/.config/fish"
  fish_config="$home/.config/fish/config.fish"
  cz "$home" "$os" "$arch" "$work" "$wsl" execute-template <"$src/dot_config/private_fish/config.fish.tmpl" >"$fish_config"
  cz "$home" "$os" "$arch" "$work" "$wsl" execute-template <"$src/dot_profile" >"$home/.profile"

  # shellcheck disable=SC2016 # expanded by fish
  check "$m: config.fish sets it outside the interactive block" 1 \
    "$(env -i HOME="$home" PATH="$PATH" fish --no-config -c 'source $argv[1]; echo $UV_VENV_SEED' "$fish_config" 2>/dev/null)"

  # shellcheck disable=SC2016 # expanded by sh
  profile='. "$HOME/.profile"; echo "${UV_VENV_SEED-}"'
  check "$m: ~/.profile exports it" 1 "$(env -i HOME="$home" PATH="$PATH" sh -c "$profile" 2>/dev/null)"
  echo 'UV_VENV_SEED=0' >"$home/.profile.local"
  check "$m: ~/.profile.local can override it" 0 "$(env -i HOME="$home" PATH="$PATH" sh -c "$profile" 2>/dev/null)"

  check "$m: the agent-identity block is still the last thing in config.fish" \
    'if set -q AGENT_IDENTITY; and set -q AGENT_IDENTITY_DIR' \
    "$(awk '/^[^[:space:]#]/ && !/^end$/ { last = $0 } END { print last }' "$fish_config")"
done <<<"$machines"

exit "$status"
