#!/usr/bin/env bash
# Checks that each kind of machine ./check renders exports UV_VENV_SEED=1 from fish's config.fish, outside the
# interactive block, and from ~/.profile, that a value a shell already has stays, that ~/.profile.local can override
# it, and that the agent-identity block stays last in config.fish. Reads each render in a throwaway home with an
# empty environment.
# Usage: uv-venv-seed.test.sh [<chezmoi source>]   (default: the one this is in)
set -euo pipefail

src="$(cd "${1:-$(dirname "$0")/..}" && pwd -P)"
tmp="$(mktemp -d)"
tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
status=0

# see <label> <expected> <command...>: compares what the command prints, and shows its errors when that differs
see() {
  local label=$1 expected=$2 got
  shift 2
  got=$("$@" 2>"$tmp/err") || true
  if [[ $got == "$expected" ]]; then echo "ok   $label"; else
    echo "FAIL $label: expected '$expected', got '$got'"
    sed 's/^/     /' "$tmp/err"
    status=1
  fi
}

machines=$(sed -n "/^machines='/,/'\$/p" "$src/check" | sed "s/^machines='//; s/'\$//")
if [[ -z $machines ]]; then
  echo "FAIL no machine list found in ./check"
  exit 1
fi

# facts <os> <arch> <isWSL> <home>: what chezmoi finds on such a machine, as ./check gives it
facts() {
  local release="" kernel=""
  if [[ $1 == linux ]]; then
    kernel=6.8.0-generic
    if [[ $(uname -s) != Linux ]]; then release=',"osRelease":{"id":"ubuntu","idLike":"debian"}'; fi
  fi
  if [[ $3 == true ]]; then kernel=5.15.167.4-microsoft-standard-WSL2; fi
  if [[ -n $kernel ]]; then kernel=",\"kernel\":{\"osrelease\":\"$kernel\"}"; fi
  printf '"chezmoi":{"os":"%s","arch":"%s","homeDir":"%s"%s%s}' "$1" "$2" "$4" "$release" "$kernel"
}

: >"$tmp/empty.toml"

# in_fish <fish commands> [<name>=<value>...]: UV_VENV_SEED in a child of a fish that ran the commands, then read the
# render's config.fish
in_fish() {
  local before=$1
  shift
  # shellcheck disable=SC2016 # expanded by fish
  env -i HOME="$home" PATH="$PATH" "$@" fish --no-config -c "$before"'; source $argv[1]; printenv UV_VENV_SEED' \
    "$home/.config/fish/config.fish"
}

# in_sh [<name>=<value>...]: UV_VENV_SEED in a child of a sh that read the render's ~/.profile
in_sh() {
  # shellcheck disable=SC2016 # expanded by sh
  env -i HOME="$home" PATH="$PATH" "$@" sh -c '. "$HOME/.profile"; printenv UV_VENV_SEED'
}

while read -r m os arch work wsl _ <&3; do
  home="$tmp/$m"
  mkdir -p "$home/.config/fish"
  data=$(printf '{"email":"e@example.com","user":"u","isWork":%s,"isWSL":%s,"agentName":"a","agentEmail":"a@example.com",%s}' \
    "$work" "$wsl" "$(facts "$os" "$arch" "$wsl" "$home")")
  chezmoi --config "$tmp/empty.toml" --persistent-state "$tmp/state" --cache "$tmp/cache" -S "$src" -D "$home" \
    --override-data "$data" execute-template <"$src/dot_config/private_fish/config.fish.tmpl" \
    >"$home/.config/fish/config.fish"
  cp "$src/dot_profile" "$home/.profile"

  see "$m: config.fish exports it outside the interactive block" 1 in_fish true
  see "$m: config.fish keeps a value fish inherits" 0 in_fish true UV_VENV_SEED=0
  see "$m: config.fish keeps a universal value" 0 in_fish 'set -Ux UV_VENV_SEED 0'
  see "$m: ~/.profile exports it" 1 in_sh
  see "$m: ~/.profile keeps a value sh inherits" 0 in_sh UV_VENV_SEED=0
  echo 'UV_VENV_SEED=0' >"$home/.profile.local"
  see "$m: ~/.profile.local can override it" 0 in_sh
  echo 'unset UV_VENV_SEED' >"$home/.profile.local"
  see "$m: ~/.profile.local comes after it" "" in_sh

  see "$m: the agent-identity block is still the last thing in config.fish" \
    'if set -q AGENT_IDENTITY; and set -q AGENT_IDENTITY_DIR' \
    awk '/^[^[:space:]#]/ && !/^end$/ { last = $0 } END { print last }' "$home/.config/fish/config.fish"
done 3<<<"$machines"

exit "$status"
