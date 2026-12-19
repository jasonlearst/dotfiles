#!/usr/bin/env bash
# Checks which commits .gitea/public-commits lets out to GitHub, in a throwaway repo with made-up addresses.
# Usage: public-commits.test.sh [<chezmoi source>]   (default: the one this is in)
set -euo pipefail

src="$(cd "${1:-$(dirname "$0")/..}" && pwd -P)"
tmp="$(mktemp -d)"
tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
status=0

unset GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS GIT_DIR GIT_WORK_TREE
unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
export HOME="$tmp/home" GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME"
git config --global user.name test
git config --global user.email me@example.com
git config --global commit.gpgsign false
git init -q -b main "$tmp/repo"
cd "$tmp/repo"
git commit -q --allow-empty -m start
start=$(git rev-parse HEAD)

# try <label> <pass|fail> [<text the output must have>]: judges the commits since start, then drops them.
try() {
  local got=pass out
  out=$(PUBLIC_EMAILS="${emails-me@example.com, other@example.com}" PRIVATE_HOST="${host-git.private.example}" \
    "$src/.gitea/public-commits" "$start" HEAD 2>&1) || got=fail
  if [[ $got == "$2" && $out == *"${3:-}"* && $out != *secret@* ]]; then echo "ok   $1"; else
    echo "FAIL $1: expected $2${3:+ with '$3'}, got $got:"
    sed 's/^/       /' <<<"$out"
    status=1
  fi
  git reset -q --hard "$start"
}
commit() { git commit -q --allow-empty "$@"; }

commit -m one && commit -m two
try "public addresses pass" pass "2 commits"
try "no new commits pass" pass "0 commits"
git -c user.email=Other@Example.com commit -q --allow-empty -m one
try "any listed address passes, whatever its case" pass
commit -m one -m "Co-Authored-By: Claude <noreply@anthropic.com>"
try "a noreply trailer passes" pass
commit -m "clone git@github.com:someone/repo.git"
try "an address in the text of a message passes" pass

commit -m one --author="Me <secret@work.example>"
try "a private author fails" fail "author's address"
GIT_COMMITTER_EMAIL=secret@work.example git commit -q --allow-empty -m one --author="Me <me@example.com>"
try "a private committer fails" fail "committer's address"
commit -m one -m "Signed-off-by: Me <secret@work.example>"
try "a private trailer fails" fail "trailer's address"
commit -m one --author="Me <secret@work.example>" && commit -m two
try "a private author under a public one fails" fail "one: the author's"

commit -m one -m "Reviewed-on: https://git.private.example/me/repo/pulls/1"
try "Gitea's link in a message fails" fail "message names"
commit -m one -m "ssh.Private.example"
try "another host on the domain fails" fail "message names"
{ printf 'one\n\nssh.private.example\n\n' && yes "a long message" | head -n 20000; } >long || true
git commit -q --allow-empty -F long && rm long
try "the domain early in a long message fails" fail "message names"
{ echo "url = https://git.private.example" && yes "a long file" | head -n 20000; } >f || true
git add f && commit -m one
try "the domain early in a long file fails" fail "changes name"
echo "url = https://git.private.example" >f && git add f && commit -m one
try "the domain in a file fails" fail "changes name"
echo "url = https://git.private.example" >f && git add f && commit -m one
git rm -q f && commit -m two
try "the domain in a file removed later fails" fail "one: its changes"
git switch -q -c side && commit -m side && git switch -q main
git merge -q --no-ff side -m "Merge side" -m "Reviewed-on: https://git.private.example/me/repo/pulls/1"
try "Gitea's link in a merge fails" fail "Merge side"

commit -m one
emails="" try "no addresses set fails" fail "PUBLIC_EMAILS is empty"
commit -m one
host="" try "no host set fails" fail "PRIVATE_HOST is empty"
commit -m one -m "Reviewed-on: https://git.private.example/me/repo/pulls/1"
host=https://git.private.example:8443/ try "a URL stands for its host" fail "message names"
commit -m "about example"
host=git.example try "a two-part host stands only for itself" pass

exit "$status"
