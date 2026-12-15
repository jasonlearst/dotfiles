#!/usr/bin/env bash
# Checks that git dd names each side of a dir-diff as the side git difftool actually puts there: a stand-in diff
# tool prints a file from its left and right folders, which the labels git dd prints must match. Covers no commit,
# one, two, A..B, A...B, --staged, -R and paths, in a throwaway repo with its own git config.
# Usage: git-dd.test.sh [<chezmoi source>]   (default: the one this is in)
set -euo pipefail

src="$(cd "${1:-$(dirname "$0")/..}" && pwd -P)"
tmp="$(mktemp -d)"
tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
status=0
indent() { sed "s/^/       /"; }

unset GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS GIT_DIR GIT_WORK_TREE
export HOME="$tmp/home" GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$tmp/bin"
install -m 755 "$src/dot_local/bin/executable_git-dd" "$tmp/bin/git-dd"
PATH="$tmp/bin:$PATH"
git config --global user.name test
git config --global user.email test@example.com
git config --global commit.gpgsign false
git config --global diff.tool show
# shellcheck disable=SC2016
git config --global difftool.show.cmd 'printf "%s|%s\n" "$(cat "$LOCAL/f")" "$(cat "$REMOTE/f")"'
git config --global difftool.prompt false

git init -q -b main "$tmp/repo"
cd "$tmp/repo"
commit() {
  echo "$1" >f
  git add f
  git commit -qm "$1"
}
commit base
git tag start
fork=$(git rev-parse --short HEAD)
git switch -qc feat
commit feat
git switch -q main
commit main2
commit main3
git switch -q feat

# check <args> <expected left|right contents> <expected labels>: runs git dd with the args, split on spaces
check() {
  local args=$1 sides=$2 labels=$3 out err
  # shellcheck disable=SC2086
  out=$(git dd $args 2>"$tmp/err") || true
  err=$(cat "$tmp/err")
  if [[ $out == "$sides" && $err == "$labels" ]]; then echo "ok   git dd $args"; else
    echo "FAIL git dd $args"
    echo "     expected sides '$sides', got '$out'"
    echo "     expected labels:"
    indent <<<"$labels"
    echo "     got:"
    indent <<<"$err"
    status=1
  fi
}

check "main...feat" "base|feat" "left:  main at $fork, where feat branched off (main has 2 newer commits not shown)
right: feat"
check "main..." "base|feat" "left:  main at $fork, where HEAD (feat) branched off (main has 2 newer commits not shown)
right: HEAD (feat)"
check "main~1...feat" "base|feat" "left:  main~1 at $fork, where feat branched off (main~1 has 1 newer commit not shown)
right: feat"
check "start...feat" "base|feat" "left:  start at $fork, where feat branched off (start has no newer commits)
right: feat"
check "main feat" "main3|feat" "left:  main
right: feat"
check "main..feat" "main3|feat" "left:  main
right: feat"
check "-R main feat" "feat|main3" "left:  feat
right: main"
check "-t show main feat" "main3|feat" "left:  main
right: feat"

echo staged >f
git add f
echo wip >f
check "" "staged|wip" "left:  the index (staged changes)
right: the working tree (files on disk)"
check "--staged" "feat|staged" "left:  HEAD (feat)
right: the index (staged changes)"
check "--cached main" "main3|staged" "left:  main
right: the index (staged changes)"
check "main" "main3|wip" "left:  main
right: the working tree (files on disk)"
check "main f" "main3|wip" "left:  main
right: the working tree (files on disk)"
check "main -- f" "main3|wip" "left:  main
right: the working tree (files on disk)"

if out=$(git dd nosuch 2>&1); then
  echo "FAIL git dd nosuch: succeeded"
  status=1
elif grep -q '^left:' <<<"$out"; then
  echo "FAIL git dd nosuch: printed labels for a revision that doesn't exist"
  status=1
else
  echo "ok   git dd nosuch: no labels, git's error"
fi

exit "$status"
