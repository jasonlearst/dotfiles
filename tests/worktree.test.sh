#!/usr/bin/env bash
# Exercises the worktree command in a throwaway clone, once per forge, with `gh`, `tea` and `bench` stubbed so no real
# issue, PR or Workbench is involved.
# Usage: worktree.test.sh [<chezmoi source>]   (default: the one this is in)
set -euo pipefail

src="$(cd "${1:-$(dirname "$0")/..}" && pwd -P)"
# The forges run at once, each in its own throwaway clone, and print in turn. A background job ignores Ctrl-C, so
# leaving early stops them.
if [[ -z ${WORKTREE_FORGE:-} ]]; then
  out="$(mktemp -d)"
  forges=(github gitea) pids=()
  trap 'kill ${pids[@]+"${pids[@]}"} 2>/dev/null || true; rm -rf "$out"' EXIT
  for forge in "${forges[@]}"; do
    WORKTREE_FORGE=$forge "$0" "$src" >"$out/$forge" 2>&1 &
    pids+=("$!")
  done
  status=0
  for i in "${!forges[@]}"; do
    wait "${pids[i]}" || status=1
    echo "== ${forges[i]}"
    cat "$out/${forges[i]}"
  done
  pids=()
  exit "$status"
fi

script="$src/dot_local/bin/executable_worktree"
# No terminal, so it never asks: on_terminal below gives it one.
wt() { bash "$script" "$@" </dev/null; }
tmp="$(mktemp -d)"
tmp="$(cd "$tmp" && pwd -P)"
sleeper=""
cleanup() {
  if [[ -n $sleeper ]]; then kill "$sleeper" 2>/dev/null || true; fi
  rm -rf "$tmp"
}
trap cleanup EXIT
export WORKTREE_REPO=test/repo

git init --quiet --bare --initial-branch=main "$tmp/origin.git"
git clone --quiet "$tmp/origin.git" "$tmp/repo" 2>/dev/null
cd "$tmp/repo"
git config user.name test
git config user.email test@example.com
printf '*.local\nsecrets/\n' >.gitignore
git add .gitignore
git commit --quiet -m base
git push --quiet origin HEAD:main

mkdir "$tmp/bin"
export PATH="$tmp/bin:$PATH"
pr_rows="$tmp/prs.tsv"
: >"$pr_rows"
# Issues by number, as gh returns them: state OPEN or CLOSED, labels, title.
issues="$tmp/issues.json"
echo '{}' >"$issues"
cat >"$tmp/bin/gh" <<EOF
#!/bin/sh
case "\$1 \$2" in
  "issue view")
    n=\$3 filter=""
    while [ \$# -gt 0 ]; do
      if [ "\$1" = --jq ]; then filter=\$2; fi
      shift
    done
    jq -e --arg n "\$n" '.[\$n]' "$issues" >/dev/null || { echo "no issue \$n" >&2; exit 1; }
    jq --arg n "\$n" '.[\$n]' "$issues" | jq -r "\${filter:-.}" ;;
  *) cat "$pr_rows" ;;
esac
EOF
# Gitea's API gives an issue's state in lower case, and answers a missing one with a message.
cat >"$tmp/bin/tea" <<EOF
#!/bin/sh
echo "\$*" >>"$tmp/tea.log"
case "\$*" in
  */issues/*)
    path=\$2
    jq --arg n "\${path##*/issues/}" 'if .[\$n] then .[\$n] | .state |= ascii_downcase
      else {message: "issue does not exist"} end' "$issues" ;;
  *page=1*) jq -R -s 'split("\n") | map(select(length > 0) | split("\t")) | map({number: (.[0] | tonumber),
    state: (if .[1] == "OPEN" then "open" else "closed" end), merged: (.[1] == "MERGED"),
    head: {ref: .[2], sha: .[3]}})' "$pr_rows" ;;
  *) echo '[]' ;;
esac
EOF
# Workbench knows the agents listed in bench-agents.json, and removes one unless bench-refuse exists.
echo '{"agents": []}' >"$tmp/bench-agents.json"
cat >"$tmp/bin/bench" <<EOF
#!/bin/sh
case "\$1" in
  status) cat "$tmp/bench-agents.json" ;;
  remove)
    echo "\$2" >>"$tmp/bench.log"
    if [ -e "$tmp/bench-refuse" ]; then echo "\$2 has commits that aren't pushed"; exit 1; fi
    path=\$(jq -r --arg n "\$2" '.agents[] | select(.name == \$n) | .path' "$tmp/bench-agents.json")
    git -C "$tmp/repo" worktree remove "\$path" && git -C "$tmp/repo" branch -q -D "\$2" ;;
esac
EOF
# Claude answers with claude-says, and fails when there's none, so the title names the branch.
cat >"$tmp/bin/claude" <<EOF
#!/bin/sh
echo "\$*" >>"$tmp/claude.log"
pwd >"$tmp/claude.cwd"
cat >"$tmp/claude.stdin"
[ -f "$tmp/claude-says" ] || exit 1
cat "$tmp/claude-says"
EOF
chmod +x "$tmp/bin/gh" "$tmp/bin/tea" "$tmp/bin/bench" "$tmp/bin/claude"
: >"$tmp/claude.log"

task() { wt "$1" "chore/$1-case" 2>/dev/null; }
# issue <number> <OPEN|CLOSED> <labels, comma-separated> <title> [<body>]
issue() {
  jq --arg n "$1" --arg s "$2" --arg l "$3" --arg t "$4" --arg b "${5:-}" \
    '.[$n] = {state: $s, title: $t, body: $b, labels: ($l | split(",") | map(select(length > 0) | {name: .}))}' \
    "$issues" >"$issues.new"
  mv "$issues.new" "$issues"
}
branch_of() { git -C "$tmp/repo/.claude/worktrees/task-$1" branch --show-current 2>/dev/null; }
# Empty commits on the same parent in the same second get the same SHA unless their messages differ, and a
# branch whose head matches a merged one counts as merged.
commit_in() { git -C "$1" commit --quiet --allow-empty -m "$2 in ${1##*/}"; }
pr() { printf '%s\t%s\tchore/%s-case\t%s\n' "$1" "$2" "$1" "$3" >>"$pr_rows"; }
head_of() { git -C "$1" rev-parse HEAD; }
pushed_head() { git -C "$1" push --quiet origin HEAD; head_of "$1"; }

failures=0
fail() { echo "FAIL  $1"; failures=$((failures + 1)); }
expect() {
  if grep -q "$2" <<<"$output"; then echo "ok    $1"; else fail "$1: expected '$2'"; fi
}
same() { if [[ $2 == "$3" ]]; then echo "ok    $1"; else fail "$1: expected '$3', got '$2'"; fi; }
exists() { [[ -e $1 ]]; }

mkdir secrets
echo key >secrets/api.env
echo cfg >app.local
echo draft >notes.txt
printf '# copied into new worktrees\nsecrets/*.env\napp.local\nnotes.txt\n' >.worktreeinclude

merged="$(task 1)"; commit_in "$merged" work; pr 1 MERGED "$(pushed_head "$merged")"
open="$(task 2)"; commit_in "$open" work; pr 2 OPEN "$(pushed_head "$open")"
closed="$(task 3)"; commit_in "$closed" work; pr 3 CLOSED "$(pushed_head "$closed")"
no_pr="$(task 4)"; commit_in "$no_pr" work
dirty="$(task 5)"; commit_in "$dirty" work; pr 5 MERGED "$(pushed_head "$dirty")"; touch "$dirty/stray"
unpushed="$(task 6)"; commit_in "$unpushed" work; pr 6 MERGED "$(pushed_head "$unpushed")"; commit_in "$unpushed" more
brand_new="$(task 7)"
running="$(task 8)"; commit_in "$running" work; pr 8 MERGED "$(pushed_head "$running")"
(cd "$running" && exec sleep 300) &
sleeper=$!
just_left="$(task 9)"; commit_in "$just_left" work; pr 9 MERGED "$(pushed_head "$just_left")"
spared="$(task 16)"; commit_in "$spared" work; pr 16 MERGED "$(pushed_head "$spared")"
local_merge="$(task 14)"; commit_in "$local_merge" work; git merge --quiet --no-ff -m "Merge chore/14-case" chore/14-case
unmerged="$(task 15)"; commit_in "$unmerged" "work on 15"

if [[ $merged == "$tmp/repo/.claude/worktrees/task-1" ]]; then echo "ok    issue worktree is named task-<issue>"; else fail "task 1 landed at $merged"; fi
if exists "$merged/secrets/api.env" && exists "$merged/app.local"; then echo "ok    ignored files in .worktreeinclude copied"; else fail "ignored files not copied"; fi
if exists "$merged/notes.txt"; then fail "untracked but not ignored file copied"; else echo "ok    unignored file not copied"; fi
if [[ -z $(git status --porcelain --ignored=no -- .claude) ]]; then echo "ok    .claude/worktrees hidden from git status"; else fail ".claude/worktrees shows in git status"; fi
if [[ $(grep -c '^/.claude/worktrees/$' .git/info/exclude) == 1 ]]; then echo "ok    exclude added once"; else fail "exclude line count is not 1"; fi

age_agent() { touch -t 202001010000 "$(git -C "$1" rev-parse --absolute-git-dir)/commondir"; }
agent() { git worktree add --quiet -b "worktree-agent-$1" ".claude/worktrees/agent-$1" origin/main; echo "$PWD/.claude/worktrees/agent-$1"; }
stale="$(agent stale)"; age_agent "$stale"
agent fresh >/dev/null
ahead="$(agent ahead)"; age_agent "$ahead"; commit_in "$ahead" work
pushed="$(agent pushed)"; age_agent "$pushed"; git -C "$pushed" push --quiet origin HEAD
git worktree add --quiet -b chore/elsewhere "$tmp/elsewhere" origin/main
printf '99\tMERGED\tchore/elsewhere\t%s\n' "$(head_of "$tmp/elsewhere")" >>"$pr_rows"

before="$(git worktree list | wc -l)"
output="$(wt clean)"
expect "dry run names the merged worktree" "would remove .*task-1 "
expect "dry run says nothing was removed" "Dry run"
same "the removals come last, by number" "$(awk '/^would remove/ { print $3 }' <<<"$output" | tr '\n' ' ')" \
  "agent-stale task-1 task-9 task-14 task-16 "
if awk '/^would remove/ { seen = 1 } seen && /^keep/ { late = 1 } END { exit !late }' <<<"$output"; then
  fail "a kept worktree came after the removals"
else
  echo "ok    the kept worktrees come first"
fi
same "and go by number too" "$(awk '/^keep/ && $2 ~ /^task-/ { print $2 }' <<<"$output" | tr '\n' ' ')" \
  "task-2 task-3 task-4 task-5 task-6 task-7 task-8 task-15 "
if [[ $(git worktree list | wc -l) != "$before" ]]; then fail "dry run removed something"; fi

output="$(wt clean --yes --keep "$just_left/" --keep task-16)"
echo "$output" | sed 's/^/      /'
expect "primary kept" "^keep  *repo  *main  *primary checkout$"
expect "merged PR removed" "^removed  *task-1  *chore/1-case  *PR #1 merged$"
expect "open PR kept" "^keep  *task-2  *chore/2-case  *PR #2 open$"
expect "closed PR kept" "task-3 .*PR #3 closed unmerged"
expect "no PR kept" "task-4 .*no PR"
expect "dirty kept" "task-5 .*uncommitted changes"
expect "unpushed commits kept" "task-6 .*branch has commits outside merged PR #6"
expect "brand-new worktree kept" "task-7 .*no PR"
expect "running process kept" "task-8 .*in use by sleep"
expect "worktree named by --keep kept" "task-9 .*named by --keep"
expect "second --keep, as clean shows it, kept" "task-16 .*named by --keep"
expect "stale agent removed" "removed .*agent-stale"
expect "fresh agent kept" "agent-fresh .*agent worktree under 24h old"
expect "agent with commits kept" "agent-ahead .*agent branch 1 ahead"
expect "pushed agent kept" "agent-pushed .*agent branch was pushed"
expect "worktree outside .claude/worktrees kept" "elsewhere .*outside .claude/worktrees"
expect "local --no-ff merge removed" "^removed  *task-14  *chore/14-case  *merged into main with --no-ff$"
expect "unmerged branch without a PR kept" "task-15 .*no PR"

if exists "$merged" || git show-ref --quiet refs/heads/chore/1-case; then fail "merged worktree or branch survived"; fi
if ! exists "$open" || ! exists "$brand_new"; then fail "a kept worktree is gone"; fi

occupied="$(task 10)"; commit_in "$occupied" work; pr 10 MERGED "$(pushed_head "$occupied")"
output="$(cd "$occupied" && wt clean --yes)"
expect "worktree the script runs in kept" "task-10 .*in use by"
expect "--keep lasts one run" "removed .*task-9 "
expect "every --keep lasts one run" "removed .*task-16 "
if ! exists "$occupied"; then fail "the worktree the script ran in is gone"; fi

output="$(cd "$occupied" && wt 11 chore/11-case 2>/dev/null)"
expect "new from a worktree lands under the primary" "^$tmp/repo/.claude/worktrees/task-11$"

output="$(wt 2 chore/2-case 2>&1)"
expect "existing issue worktree reused" "Reusing .*task-2"

# Long paths, to make the list longer than the 64 KB a pipe holds.
long="$(printf '%0200d' 0)"
for i in $(seq 1 80); do git worktree add --quiet --no-checkout --detach "$tmp/z-long/$long/$long/$long/$long/$i" origin/main; done
if output="$(wt 2 chore/2-case 2>&1)"; then expect "a long list of worktrees doesn't stop it" "Reusing .*task-2"; else fail "worktree stopped with $? on a long list: $output"; fi
rm -rf "$tmp/z-long"
git worktree prune

git branch --quiet fix/12-old-name origin/main
git push --quiet origin fix/12-old-name
git branch --quiet -D fix/12-old-name
output="$(wt 12 feat/12-new-name 2>&1)"
expect "issue's existing remote branch reused" "already has branch fix/12-old-name"
if [[ $(git -C .claude/worktrees/task-12 branch --show-current) == fix/12-old-name ]]; then echo "ok    task-12 is on the old branch"; else fail "task-12 is on the wrong branch"; fi

git branch --quiet chore/130-other origin/main
output="$(wt 13 chore/13-case 2>&1)"
if grep -q "already has branch" <<<"$output"; then fail "issue 13 matched issue 130's branch"; else echo "ok    issue 13 ignores issue 130's branch"; fi

output="$(wt probe docs/probe 2>/dev/null)"
expect "named worktree for non-issue work" "^$tmp/repo/.claude/worktrees/probe$"

gone="$(task 17)"
rm -rf "$gone"
if output="$(wt 17 chore/17-case 2>&1)"; then fail "new reused a missing worktree: $output"; else expect "new refuses a missing worktree" "directory is missing"; fi
git worktree prune
output="$(wt 17 chore/17-case 2>/dev/null)"
if [[ -d $output ]]; then echo "ok    new works again after prune"; else fail "new after prune gave '$output'"; fi

unmounted="$(task 18)"
git worktree lock "$unmounted"
mv "$unmounted" "$tmp/unmounted"
if output="$(wt list 2>&1)"; then echo "ok    list survives a locked worktree whose directory is unavailable"; else fail "list failed: $output"; fi
expect "unavailable locked worktree kept" "task-18 .*keep: locked, directory unavailable"
if [[ $(wc -l <<<"$output") -eq $(($(git worktree list | wc -l) + 1)) ]]; then echo "ok    list goes on past it"; else fail "list stopped early"; fi
mv "$tmp/unmounted" "$unmounted"

git_quiet() { git -c user.name=test -c user.email=test@example.com "$@" >/dev/null 2>&1; }

# A second clone, so these cases can move origin's default branch without touching the first one's worktrees.
git clone --quiet "$tmp/origin.git" "$tmp/other" 2>/dev/null
advance_origin() { git_quiet -C "$tmp/other" pull --ff-only && git_quiet -C "$tmp/other" commit --allow-empty -m "$1" && git_quiet -C "$tmp/other" push origin HEAD:main; }
outside() { git worktree add --quiet --no-track -b "$2" "$tmp/outside/$1" "${3:-origin/main}" && echo "$tmp/outside/$1"; }
prepare() { (cd "$1" && wt prepare 2>&1); }
git fetch --quiet origin

fresh_wt="$(outside fresh feat/probe-30-reply-ready)"
busy_wt="$(outside busy feat/31-case)"
dirty_wt="$(outside dirty feat/32-case)"
echo draft >"$dirty_wt/stray"
commit_in "$busy_wt" work
echo mine >"$fresh_wt/app.local"
mkdir "$fresh_wt/secrets"
busy_head="$(head_of "$busy_wt")" dirty_head="$(head_of "$dirty_wt")" fresh_start="$(head_of "$fresh_wt")"
advance_origin "ahead of every worktree"
new_base="$(git -C "$tmp/origin.git" rev-parse main)"

output="$(prepare "$fresh_wt")"
expect "prepare reports the fetch" "^Fetched origin$"
expect "prepare reports the fast-forward" "^Fast-forwarded feat/probe-30-reply-ready to origin/main, 1 commit"
same "a fresh branch behind origin is fast-forwarded" "$(head_of "$fresh_wt")" "$new_base"
expect "prepare copies a missing included file" "^Copied secrets/api.env$"
same "prepare copied its content" "$(cat "$fresh_wt/secrets/api.env" 2>/dev/null)" key
same "prepare keeps a file that's already there" "$(cat "$fresh_wt/app.local")" mine
same "prepare prints the path last" "$(tail -n 1 <<<"$output")" "$fresh_wt"
same "prepare fast-forwarded from where the branch started" "$(git -C "$fresh_wt" rev-parse 'HEAD@{1}')" "$fresh_start"

output="$(prepare "$busy_wt")"
expect "a branch with its own commits is left alone" "^Left feat/31-case where it is: 1 commit(s) of its own"
same "its head hasn't moved" "$(head_of "$busy_wt")" "$busy_head"
expect "its missing files are still copied" "^Copied app.local$"

output="$(prepare "$dirty_wt")"
expect "a branch with uncommitted changes is left alone" "^Left feat/32-case where it is: uncommitted changes"
same "its head hasn't moved either" "$(head_of "$dirty_wt")" "$dirty_head"
same "its uncommitted file is untouched" "$(cat "$dirty_wt/stray")" draft

new_wt="$(wt 33 chore/33-case 2>/dev/null)"
new_before="$(head_of "$new_wt") $(git -C "$new_wt" status --porcelain --ignored) $(ls -AlR "$new_wt" | cksum)"
output="$(prepare "$new_wt")"
expect "prepare finds new's worktree level with the base" "^chore/33-case is level with origin/main$"
same "prepare changes nothing on a worktree new made" "$(head_of "$new_wt") $(git -C "$new_wt" status --porcelain --ignored) $(ls -AlR "$new_wt" | cksum)" "$new_before"
if grep -q '^Copied' <<<"$output"; then fail "prepare copied into a worktree new made"; else echo "ok    prepare copies nothing new already copied"; fi

if output="$(wt prepare 2>&1)"; then fail "prepare ran in the primary checkout"; else expect "prepare refuses the primary checkout" "primary checkout"; fi

detached_wt="$tmp/outside/detached"
git worktree add --quiet --detach "$detached_wt" origin/main
output="$(prepare "$detached_wt")"
expect "prepare says why a detached HEAD isn't moved" "Not fast-forwarded: detached HEAD"

clash_wt="$(outside clash feat/37-case)"
clash_head="$(head_of "$clash_wt")"
echo mine >"$clash_wt/clash.local"
git_quiet -C "$tmp/other" pull --ff-only
echo theirs >"$tmp/other/clash.local"
git_quiet -C "$tmp/other" add -f clash.local
advance_origin "track a file the worktree has ignored"
output="$(prepare "$clash_wt")"
expect "a fast-forward that would overwrite an ignored file is refused" "^Left feat/37-case where it is: git couldn't fast-forward"
same "the ignored file is kept" "$(cat "$clash_wt/clash.local")" mine
same "the branch isn't moved" "$(head_of "$clash_wt")" "$clash_head"

git fetch --quiet origin
merged_wt="$(outside merged feat/35-case "$new_base")"
commit_in "$merged_wt" "merged on origin"
git_quiet -C "$merged_wt" push origin HEAD
git_quiet -C "$tmp/other" fetch origin
git_quiet -C "$tmp/other" merge --no-ff -m "Merge feat/35-case" origin/feat/35-case
git_quiet -C "$tmp/other" push origin HEAD:main
advance_origin "after the merge"
merged_head="$(head_of "$merged_wt")"
output="$(prepare "$merged_wt")"
expect "a branch already merged into the base is left alone" "^Left feat/35-case where it is: already merged into main"
same "so clean still recognises its head" "$(head_of "$merged_wt")" "$merged_head"

if output="$(cd "$new_wt" && wt prepare extra 2>&1)"; then fail "prepare accepted an argument"; else expect "prepare takes no arguments" "usage: worktree prepare"; fi

# The local main is ahead of origin by the --no-ff merge of chore/14-case made above.
local_main_wt="$(outside from-local feat/36-case main)"
local_main_head="$(head_of "$local_main_wt")"
output="$(prepare "$local_main_wt")"
expect "a branch from a local main ahead of origin is left alone" "^Left feat/36-case where it is: it starts from local main, [0-9]* commit(s) ahead of origin/main"
same "and stays on local main" "$(head_of "$local_main_wt")" "$local_main_head"

# The probe's layout: each rule of .worktreeinclude against new and prepare.
cp .worktreeinclude "$tmp/worktreeinclude.before"
cat >>.git/info/exclude <<'RULES'
.env
*.key
local.properties
link.env
node_modules/
vendor/
cache/
RULES
cat >.worktreeinclude <<'RULES'
# comment
.env
**/local.properties
/top.local
*.key
!admin/x.key
link.env
cache/
vendor/keep/*.txt
RULES
mkdir -p admin android/app src/cache/deep cache sub/cache node_modules/pkg vendor/keep
printf root >.env
printf admin >admin/.env
printf a >android/local.properties
printf b >android/app/local.properties
printf t >top.local
printf n >admin/top.local
printf k >admin/y.key
printf x >admin/x.key
printf c >cache/one
printf d >src/cache/deep/two
printf s >sub/cache/three
printf p >node_modules/pkg/.env
printf w >vendor/keep/listed.txt
printf z >vendor/keep/skip.md
printf 'spaced' >'admin/has space.key'
printf f >tracked.key
git add -f tracked.key
git_quiet commit -m "a tracked file that matches"
printf changed >tracked.key
ln -s .env link.env

check_matching() {
  local wt="$1" by="$2" file
  for file in .env admin/.env android/local.properties android/app/local.properties top.local admin/y.key "admin/has space.key" \
    cache/one src/cache/deep/two sub/cache/three vendor/keep/listed.txt; do
    if [[ -f $wt/$file && ! -L $wt/$file ]]; then echo "ok    $by copies $file"; else fail "$by didn't copy $file"; fi
  done
  for file in admin/top.local admin/x.key link.env node_modules/pkg/.env vendor/keep/skip.md; do
    if [[ -e $wt/$file || -L $wt/$file ]]; then fail "$by copied $file"; else echo "ok    $by leaves out $file"; fi
  done
  if [[ ! -e $wt/tracked.key ]]; then echo "ok    $by never copies a tracked file"; else fail "$by copied a tracked file"; fi
}

match_new="$(wt 40 chore/40-case 2>/dev/null)"
check_matching "$match_new" new
match_prepared="$(outside match feat/41-case)"
prepare "$match_prepared" >/dev/null
check_matching "$match_prepared" prepare

printf kept >"$match_prepared/admin/.env"
output="$(prepare "$match_prepared")"
same "a file already in the worktree is kept" "$(cat "$match_prepared/admin/.env")" kept
if grep -q "Copied" <<<"$output"; then fail "a second prepare copied again: $output"; else echo "ok    a second prepare copies nothing"; fi

link_wt="$(outside link feat/42-case)"
mkdir "$tmp/elsewhere-dir"
ln -s "$tmp/elsewhere-dir" "$link_wt/admin"
output="$(prepare "$link_wt")"
expect "a file behind a symlink in the worktree is skipped" "^Skipped admin/.env: it's behind a symlink"
if [[ -z $(ls -A "$tmp/elsewhere-dir") ]]; then echo "ok    nothing is written outside the worktree"; else fail "a copy landed outside the worktree"; fi

printf '/top.local\r\n' >.worktreeinclude
crlf_wt="$(outside crlf feat/43-case)"
output="$(prepare "$crlf_wt")"
expect "a CRLF .worktreeinclude works" "^Copied top.local$"

rm .worktreeinclude
bare_wt="$(outside bare feat/44-case)"
output="$(prepare "$bare_wt")"
if grep -q "Copied" <<<"$output"; then fail "copied without a .worktreeinclude"; else echo "ok    no .worktreeinclude, nothing copied"; fi

mv "$tmp/worktreeinclude.before" .worktreeinclude

git branch --quiet fix/19-old-name origin/main
git push --quiet origin fix/19-old-name
if output="$(wt 19 feat/19-new-name 2>&1)"; then
  expect "an issue's branch that is both local and on origin is reused" "already has branch fix/19-old-name"
else
  fail "new stopped with $? for an issue whose branch is both local and on origin: $output"
fi

# The local main, ahead of origin by its own merges, now merges origin: origin's tip becomes a merged head.
git fetch --quiet origin
git_quiet merge --no-ff -m "Merge origin/main" origin/main
same "the local main merged origin" "$(git rev-parse 'HEAD^2')" "$(git rev-parse origin/main)"
on_merged_head="$(wt 50 chore/50-case 2>/dev/null)"
output="$(wt clean)"
expect "a fresh branch on a merged head is kept" "keep .*task-50 .*no commits of its own"
git push --quiet origin main
output="$(wt clean)"
expect "and still kept once that merge is pushed" "keep .*task-50 .*no commits of its own"

advance_origin "after the local merge"
output="$(prepare "$on_merged_head")"
expect "prepare fast-forwards a fresh branch that sat on a merged head" "^Fast-forwarded chore/50-case to origin/main"
git_quiet merge --no-ff -m "Merge origin/main again" origin/main
same "the fast-forwarded head is a merged head again" "$(git rev-parse 'HEAD^2')" "$(head_of "$on_merged_head")"
output="$(wt clean)"
expect "a fresh branch that prepare fast-forwarded is kept" "keep .*task-50 .*no commits of its own"

commit_in "$on_merged_head" "work on 50"
git_quiet merge --no-ff -m "Merge chore/50-case" chore/50-case
output="$(wt clean)"
expect "once it has work of its own and is merged, it goes" "^would remove  *task-50  *chore/50-case  *merged into main with --no-ff$"
rm "$(git rev-parse --path-format=absolute --git-common-dir)/logs/refs/heads/chore/50-case"
output="$(wt clean)"
expect "a merged branch whose reflog is missing is kept" "keep .*task-50 .*its reflog can't say"

wb_wt="$(outside workbench feat/70-case)"
commit_in "$wb_wt" work
printf '70\tMERGED\tfeat/70-case\t%s\n' "$(pushed_head "$wb_wt")" >>"$pr_rows"
agents() { jq -n --arg p "$wb_wt" --arg s "$1" '{agents: [{kind: "project", name: "repo", path: "x", sessions: []},
  {kind: "agent", name: "feat/70-case", path: $p, sessions: [{state: $s}]}]}' >"$tmp/bench-agents.json"; }
agents working
output="$(wt clean)"
expect "a Workbench worktree whose agent is working is kept" "keep .*workbench .*its Workbench agent is working"
agents idle
output="$(wt clean)"
expect "a merged Workbench worktree is offered for removal" "^would remove  *outside/workbench  *feat/70-case  *PR #70 merged, through Workbench$"
touch "$tmp/bench-refuse"
output="$(wt clean --yes)"
expect "Workbench's refusal is passed on, and the worktree kept" "keep .*workbench .*Workbench refused: feat/70-case has commits that aren't pushed"
if ! exists "$wb_wt"; then fail "a worktree Workbench refused to remove is gone"; fi
rm "$tmp/bench-refuse"
output="$(wt clean --yes)"
expect "a merged Workbench worktree is removed through Workbench" "^removed  *outside/workbench  *feat/70-case  *PR #70 merged, through Workbench$"
same "by the agent's name" "$(tail -n 1 "$tmp/bench.log")" feat/70-case
if exists "$wb_wt"; then fail "the Workbench worktree is still there"; fi
echo '{"agents": []}' >"$tmp/bench-agents.json"

# A base other than origin's default branch, as a repo's Tasks section can name.
git_quiet -C "$tmp/other" pull --ff-only
git_quiet -C "$tmp/other" checkout -b develop
git_quiet -C "$tmp/other" commit --allow-empty -m "only on develop"
git_quiet -C "$tmp/other" push origin develop
git fetch --quiet origin
default_wt="$(wt 60 chore/60-case 2>/dev/null)"
develop_wt="$(wt 61 chore/61-case --base develop 2>/dev/null)"
same "new starts from origin's default branch" "$(head_of "$default_wt")" "$(git rev-parse origin/main)"
same "--base makes new start from that branch" "$(head_of "$develop_wt")" "$(git rev-parse origin/develop)"
issue 62 OPEN chore "Work for develop"
wt 62 --base origin/develop >/dev/null 2>&1 || true
same "--base takes origin/ too, and works for an issue" "$(git rev-parse "$(branch_of 62)" 2>/dev/null)" "$(git rev-parse origin/develop)"
commit_in "$develop_wt" "work for develop"
git -C "$develop_wt" push --quiet origin HEAD
git_quiet -C "$tmp/other" fetch origin
git_quiet -C "$tmp/other" merge --no-ff -m "Merge chore/61-case" origin/chore/61-case
git_quiet -C "$tmp/other" push origin develop
output="$(wt clean)"
expect "without --base, a merge into another base isn't seen" "keep .*task-61 .*no PR"
output="$(wt clean --base develop)"
expect "with it, clean judges merges by that base" "^would remove  *task-61  *chore/61-case  *merged into develop with --no-ff$"
output="$(wt list --base develop)"
expect "and so does list" "task-61 .*remove: merged into develop with --no-ff"
if output="$(wt list --base nope 2>&1)"; then fail "list took a base origin doesn't have"; else expect "a base origin doesn't have is refused" "origin has no branch nope"; fi

# worktree <issue>: the issue names the branch.
issue 80 OPEN bug 'Foo: bar baz!'
issue 81 OPEN enhancement 'One two three four five six seven eight nine ten'
issue 82 OPEN '' 'Unlabelled: does it get feat?'
issue 83 OPEN chore 'Named by hand'
issue 84 OPEN bug 'Already has a branch'
issue 85 CLOSED bug 'Closed already'
issue 86 OPEN 'question,chore' 'The second label picks the type'
issue 87 OPEN bug '!!!'
: >"$tmp/tea.log"

output="$(wt 80 2>/dev/null)"
same "a bug's branch is fix/<issue>-<title slug>" "$(branch_of 80)" fix/80-foo-bar-baz
same "at .claude/worktrees/task-<issue>, its path all it prints" "$output" "$tmp/repo/.claude/worktrees/task-80"
same "from the base" "$(git rev-parse "$(branch_of 80)")" "$(git rev-parse origin/main)"
if exists "$output/secrets/api.env"; then echo "ok    it copies the .worktreeinclude files"; else fail "worktree <issue> didn't copy secrets/api.env"; fi
output="$(wt 80 2>&1)"
expect "it says what's next, with no number to type" "as fix/80-foo-bar-baz, and run /task\.$"
expect "a second run reuses it" "Reusing .*task-80"
wt 81 >/dev/null 2>&1 || true
same "the slug stops at six words" "$(branch_of 81)" feat/81-one-two-three-four-five-six
wt 82 >/dev/null 2>&1 || true
same "an issue with no label gets feat" "$(branch_of 82)" feat/82-unlabelled-does-it-get-feat
wt '#83' --branch chore/83-my-name >/dev/null 2>&1 || true
same "--branch overrides the name" "$(branch_of 83)" chore/83-my-name
git branch --quiet fix/84-earlier-name origin/main
calls="$(wc -l <"$tmp/claude.log")"
output="$(wt 84 2>&1)"
expect "an issue's existing branch is reused" "already has branch fix/84-earlier-name"
same "without asking Claude for a name" "$(wc -l <"$tmp/claude.log")" "$calls"
same "and checked out" "$(branch_of 84)" fix/84-earlier-name
wt 86 >/dev/null 2>&1 || true
same "the first label with a type gives it" "$(branch_of 86)" chore/86-the-second-label-picks-the-type
issue 93 OPEN bug 'Fix(worktree): crash on start'
wt 93 >/dev/null 2>&1 || true
same "a conventional-commit prefix in the title is dropped" "$(branch_of 93)" fix/93-crash-on-start
issue 94 OPEN bug "$(printf 'A tab\there')"
output="$(wt 94 2>&1)"
same "a tab in the title is a space" "$(branch_of 94)" fix/94-a-tab-here
expect "in what it prints too" "^Issue 94: A tab here$"
if output="$(wt 85 2>&1)"; then fail "a closed issue got a worktree without a terminal"; else expect "a closed issue is refused without a terminal" "issue 85 is closed.*Pass --yes"; fi
if exists .claude/worktrees/task-85 || [[ -n $(git branch --list '*/85-*') ]]; then fail "the refusal made something"; else echo "ok    and nothing is made"; fi
wt 85 --yes >/dev/null 2>&1 || true
same "--yes makes it anyway" "$(branch_of 85)" fix/85-closed-already
if output="$(wt 87 2>&1)"; then fail "a title with no letters or digits named a branch"; else expect "a title with nothing to name a branch by asks for --branch" "pass --branch"; fi
if output="$(wt 99 2>&1)"; then fail "an issue the forge doesn't have was made"; else expect "an issue the forge doesn't have is refused" "can't read issue 99"; fi
if [[ $WORKTREE_FORGE == gitea ]]; then
  if grep -q -- --login "$tmp/tea.log"; then fail "tea was given a login: $(grep -m1 -- --login "$tmp/tea.log")"; else echo "ok    tea acts as whoever runs it"; fi
  if grep -q '^api /repos/test/repo/issues/80$' "$tmp/tea.log"; then echo "ok    tea read the issue"; else fail "tea didn't read issue 80"; fi
fi
# Claude Haiku writes the summary when it answers. Without perl to time it out, it's never asked.
if command -v perl >/dev/null; then
  issue 90 OPEN bug 'A long title nobody would want as a branch name' 'The body says what to change.'
  echo 'fix-90-keep-fresh-worktrees-on-clean' >"$tmp/claude-says"
  output="$(wt 90 2>&1)"
  same "Claude's summary names the branch, less a type or number it repeats" "$(branch_of 90)" fix/90-keep-fresh-worktrees-on-clean
  expect "and says so" "Summary by Claude Haiku: keep-fresh-worktrees-on-clean"
  if grep -q -- '-p --model haiku ' "$tmp/claude.log"; then echo "ok    it asks the haiku model by its alias"; else fail "claude wasn't asked for haiku: $(tail -n 1 "$tmp/claude.log")"; fi
  if grep -q 'The body says what to change.' "$tmp/claude.stdin" && grep -q 'A long title' "$tmp/claude.stdin"; then echo "ok    with the issue's title and body"; else fail "claude didn't get the title and body"; fi
  case "$(cat "$tmp/claude.cwd")" in "$tmp/repo"*) fail "claude ran in the repo, where its CLAUDE.md applies" ;; *) echo "ok    outside the repo" ;; esac
  calls="$(wc -l <"$tmp/claude.log")"
  issue 91 OPEN chore 'Named by hand again'
  wt 91 --branch chore/91-by-hand >/dev/null 2>&1 || true
  same "--branch skips Claude" "$(wc -l <"$tmp/claude.log")" "$calls"
  issue 92 OPEN bug 'Claude says nothing'
  : >"$tmp/claude-says"
  output="$(wt 92 2>&1)"
  same "an empty answer falls back to the title" "$(branch_of 92)" fix/92-claude-says-nothing
  expect "and says so" "Summary from the title"
  issue 95 OPEN bug 'Claude says too much'
  printf 'Here is a branch name:\nkeep-it-short\n' >"$tmp/claude-says"
  wt 95 >/dev/null 2>&1 || true
  same "an answer that isn't a bare summary falls back to the title" "$(branch_of 95)" fix/95-claude-says-too-much
  issue 96 OPEN bug 'Claude talks in sentences'
  echo 'Sure! keep fresh worktrees' >"$tmp/claude-says"
  wt 96 >/dev/null 2>&1 || true
  same "and so does a sentence" "$(branch_of 96)" fix/96-claude-talks-in-sentences
  rm "$tmp/claude-says"
else
  echo "skip  Claude's summary: perl isn't installed"
fi

# worktree issues: where a worktree's issues come from. Its source goes to stderr, so stdout is only the numbers.
issues_in() { (cd "$1" && shift && wt issues "$@" 2>/dev/null); }
told_in() { (cd "$1" && shift && { wt issues "$@" >/dev/null; } 2>&1) || true; }
list_of() { git config --get "branch.$1.issues" || true; }

same "worktree <issue> records the issue" "$(list_of fix/80-foo-bar-baz)" 80
same "worktree issues prints it" "$(issues_in .claude/worktrees/task-80)" 80
output="$(told_in .claude/worktrees/task-80)"
expect "and says it was recorded" "^Recorded for fix/80-foo-bar-baz$"
same "it works from a folder inside the worktree" "$(issues_in .claude/worktrees/task-80/secrets)" 80
same "so does worktree <number> <branch>" "$(list_of chore/60-case)" 60

named_wt="$(outside named fix/100-by-its-name)"
same "with nothing recorded, the branch's number is the issue" "$(issues_in "$named_wt")" 100
output="$(told_in "$named_wt")"
expect "and it says that's from the name" "^From the branch's name, fix/100-by-its-name$"
git worktree add --quiet --no-track -b docs/no-number .claude/worktrees/task-101 origin/main
same "then the folder's" "$(issues_in .claude/worktrees/task-101)" 101
output="$(told_in .claude/worktrees/task-101)"
expect "and it says so" "^From the folder's name, task-101$"
git worktree add --quiet --no-track -b docs/103-in-the-branch .claude/worktrees/task-102 origin/main
same "the branch's number comes before the folder's" "$(issues_in .claude/worktrees/task-102)" 103

button_wt="$(outside button feat/made-by-a-button)"
if output="$(cd "$button_wt" && wt issues 2>&1)"; then fail "a worktree with no issue had one: $output"; else expect "no issue anywhere is a failure that says so" "no issues recorded for feat/made-by-a-button"; fi
same "recording prints the list, each once and without #" "$(issues_in "$button_wt" 104 '#105' 104)" "104 105"
same "and worktree issues gives it from then on" "$(issues_in "$button_wt")" "104 105"
output="$(told_in "$button_wt" 105 106)"
expect "recording again says what it drops" "^Recorded for feat/made-by-a-button, which no longer has 104$"
same "and replaces the list" "$(issues_in "$button_wt")" "105 106"
output="$(told_in "$button_wt" 105 106 107)"
expect "adding one drops nothing" "^Recorded for feat/made-by-a-button$"
issues_in "$named_wt" 108 >/dev/null
same "a recorded list comes before the branch's number" "$(issues_in "$named_wt")" 108
if output="$(wt issues 2>&1)"; then fail "worktree issues ran in the primary checkout"; else expect "worktree issues refuses the primary checkout" "primary checkout"; fi
if output="$(wt issues 12 2>&1)"; then fail "worktree issues recorded in the primary checkout"; else expect "to record too" "primary checkout"; fi
if output="$(cd "$detached_wt" && wt issues 12 2>&1)"; then fail "issues were recorded for a detached HEAD"; else expect "a detached HEAD has no branch to record for" "HEAD is detached"; fi
if (cd "$button_wt" && wt issues 12 x 2>/dev/null); then fail "worktree issues took a word"; else echo "ok    worktree issues takes only numbers"; fi
same "and leaves the list alone" "$(issues_in "$button_wt")" "105 106 107"

issue 106 OPEN bug 'Recorded by hand'
output="$(wt 106 2>&1)"
expect "worktree <issue> finds the worktree that has it on its list" "Reusing $button_wt$"
same "and leaves the list as it was" "$(list_of feat/made-by-a-button)" "105 106 107"
expect "and says what else it's for" "^It's for issues 105 106 107$"

# worktree <issue> <issue>...: the first is the lead.
issue 110 OPEN enhancement 'Lead title'
issue 111 OPEN bug 'fix: second title here'
issue 112 OPEN chore 'Third'
issue 113 CLOSED bug 'Closed one'
issue 114 OPEN bug 'Has a branch of its own'
git branch --quiet fix/114-of-its-own origin/main
made_nothing() {
  if exists ".claude/worktrees/task-$2" || [[ -n $(git branch --list "*/$2-*") ]]; then fail "$1 made something"; else echo "ok    $1 makes nothing"; fi
}
if output="$(wt 110 199 2>&1)"; then fail "several issues with one the forge doesn't have were made"; else expect "one that can't be read stops them all" "can't read issue 199 .*nothing was made"; fi
made_nothing "an unreadable issue" 110
if output="$(wt 110 113 2>&1)"; then fail "several issues with a closed one were made"; else expect "so does a closed one" "issue 113 is closed, so nothing was made. Pass --yes"; fi
made_nothing "a closed issue" 110
if output="$(wt 110 114 2>&1)"; then fail "an issue with a branch of its own was taken"; else expect "so does one with a branch of its own" "issue 114 already has branch fix/114-of-its-own, so nothing was made"; fi
made_nothing "another issue's branch" 110

output="$(wt 110 '#111' 110 2>/dev/null)"
same "several issues make the lead's worktree, its path all it prints" "$output" "$tmp/repo/.claude/worktrees/task-110"
same "on a branch with the lead's type and number, named from every title" "$(branch_of 110)" feat/110-lead-title-second-title-here
same "and record them all" "$(issues_in "$output")" "110 111"
output="$(wt 111 2>&1 >/dev/null)"
expect "worktree <another> reuses it" "Reusing .*/task-110$"
expect "and ends with /task, with no number" "and run /task\.$"
output="$(wt 110 111 2>&1 >/dev/null)"
expect "so does the same list again" "Reusing .*/task-110$"
output="$(wt 111 110 2>&1 >/dev/null)"
expect "and in another order" "Reusing .*/task-110$"
same "the list stays in its first order" "$(list_of "$(branch_of 110)")" "110 111"
output="$(wt 110 112 2>&1 >/dev/null)"
same "another issue joins the lead's worktree" "$(list_of "$(branch_of 110)")" "110 111 112"
issue 115 OPEN bug 'New lead'
if output="$(wt 115 112 2>&1)"; then fail "an issue on another worktree's list was taken"; else expect "one on another worktree's list is refused" "issue 112 already has branch feat/110-"; fi
made_nothing "another worktree's issue" 115
wt 115 113 --yes --branch fix/115-by-hand >/dev/null 2>&1 || true
same "--yes and --branch work with several" "$(branch_of 115) $(list_of fix/115-by-hand)" "fix/115-by-hand 115 113"
if command -v perl >/dev/null; then
  issue 116 OPEN bug 'Title of 116' 'Body of 116'
  issue 117 OPEN bug 'Title of 117' 'Body of 117'
  echo '116-117-cover-both-issues' >"$tmp/claude-says"
  wt 116 117 >/dev/null 2>&1 || true
  same "Claude's summary drops every issue's number" "$(branch_of 116)" fix/116-cover-both-issues
  same "and was written from all of them" "$(grep -cE '^(Title: Title|Body) of 11[67]$' "$tmp/claude.stdin")" 4
  rm "$tmp/claude-says"
fi
wt 118 not-a-number >/dev/null 2>&1 || true
same "a number and a branch is still worktree <name> <branch>" "$(branch_of 118) $(list_of not-a-number)" "not-a-number 118"
wt plain docs/plain >/dev/null 2>&1 || true
same "and a worktree without an issue records none" "$(list_of docs/plain)" ""

# An issue's number in a name isn't proof the branch is its own; a recorded list is.
issue 129 OPEN bug 'New work'
issue 131 OPEN bug 'A number in a name'
git branch --quiet feat/131-factor-login origin/main
if output="$(wt 129 131 2>&1)"; then fail "a branch that may be the issue's own was passed over"; else expect "a branch that only looks like the issue's own says how to go on" "already has branch feat/131-factor-login.*pass --yes"; fi
made_nothing "a branch that only looks like another issue's" 129
wt 129 131 --yes >/dev/null 2>&1 || true
same "--yes goes on past it" "$(list_of "$(branch_of 129)")" "129 131"
output="$(wt 131 2>&1)"
expect "and the recorded worktree is then the issue's" "Reusing .*/task-129$"
issue 132 OPEN bug 'Another lead'
if output="$(wt 132 131 --yes 2>&1)"; then fail "--yes took an issue off another worktree's list"; else expect "--yes doesn't get past a recorded list" "issue 131 already has branch fix/129-"; fi
made_nothing "an issue on a recorded list" 132

git branch --quiet fix/133-merged-and-deleted origin/main
git push --quiet origin fix/133-merged-and-deleted
git branch --quiet -D fix/133-merged-and-deleted
git_quiet -C "$tmp/other" push origin --delete fix/133-merged-and-deleted
issue 133 OPEN bug 'Left open by its merged PR'
same "a deleted branch's remote ref is still here" "$(git for-each-ref --format='%(refname:lstrip=3)' 'refs/remotes/origin/*/133-*')" fix/133-merged-and-deleted
wt 132 133 >/dev/null 2>&1 || true
same "but doesn't count as the issue's branch" "$(list_of "$(branch_of 132)")" "132 133"

issue 134 OPEN bug 'Has a worktree'
issue 135 OPEN bug 'Has one too'
wt 134 >/dev/null 2>&1 || true
wt 135 >/dev/null 2>&1 || true
if output="$(wt 134 135 --branch fix/135-has-one-too 2>&1)"; then fail "--branch put another worktree's issue on the lead's"; else expect "--branch naming the other issue's branch doesn't move it to the lead's" "issue 135 already has branch fix/135-has-one-too"; fi
same "and neither list changes" "$(list_of fix/134-has-a-worktree) $(list_of fix/135-has-one-too)" "134 135"

# Taken off a list, an issue isn't that worktree's any more, whatever the names say.
issue 136 OPEN bug 'Taken off'
issue 137 OPEN bug 'Stays on'
wt 136 137 >/dev/null 2>&1 || true
off_wt="$tmp/repo/.claude/worktrees/task-136"
issues_in "$off_wt" 137 >/dev/null || true
if output="$(wt 136 2>&1)"; then fail "an issue went back on a list it was taken off"; else expect "the folder's own issue, taken off, is refused" "task-136 is for issue 137 now"; fi
same "and stays off" "$(issues_in "$off_wt")" 137
output="$(wt 137 2>&1)"
expect "the one that stayed still finds it" "Reusing .*/task-136$"
issue 138 OPEN bug 'Not the number in the name'
named_off="$(outside named-off feat/138-factor-login)"
issues_in "$named_off" 139 >/dev/null || true
wt 138 >/dev/null 2>&1 || true
same "a name whose branch lists other issues isn't matched" "$(branch_of 138)" fix/138-not-the-number-in-the-name
same "and its list is left alone" "$(issues_in "$named_off")" 139

# A rebase detaches HEAD, and the list is still the branch's.
issue 140 OPEN bug 'Being rebased'
issue 141 OPEN bug 'Along with it'
rebased="$(wt 140 141 2>/dev/null)"
commit_in "$rebased" work
git_quiet -C "$rebased" -c sequence.editor="sed -i.bak 's/^pick/edit/'" rebase -i --keep-empty HEAD~1 || true
same "a rebase is under way, with HEAD detached" "$(git -C "$rebased" branch --show-current)" ""
same "worktree issues still has the whole list" "$(issues_in "$rebased")" "140 141"
same "and records to the branch" "$(issues_in "$rebased" 140 141 142) $(list_of fix/140-being-rebased-along-with-it)" "140 141 142 140 141 142"
git_quiet -C "$rebased" rebase --abort
same "which has it once the rebase ends" "$(issues_in "$rebased")" "140 141 142"

gone_wt="$(wt 119 chore/119-case 2>/dev/null)"
commit_in "$gone_wt" work
printf '119\tMERGED\tchore/119-case\t%s\n' "$(pushed_head "$gone_wt")" >>"$pr_rows"
wt clean --yes >/dev/null
same "clean takes the record away with the branch" "$(list_of chore/119-case)" ""
# A branch can go without its config, as when its ref is deleted directly.
git config branch.feat/no-longer-here.issues 120
issue 120 OPEN bug 'Recorded for a branch that is gone'
wt 120 >/dev/null 2>&1 || true
same "a record whose branch is gone is ignored" "$(branch_of 120)" fix/120-recorded-for-a-branch-that-is

output="$(cd "$tmp" && bash "$script" --help)"
expect "--help covers worktree issues" "^worktree issues$"
expect "--help works outside a repo, and covers .worktreeinclude" "^\.worktreeinclude$"
expect "and Workbench's button" "^Workbench's button$"

# on_terminal <answer> <args>...: runs worktree on a terminal, typing <answer> when it asks.
on_terminal() {
  python3 - "$@" <<'PTY'
import os, pty, sys
answer, args = sys.argv[1], sys.argv[2:]
pid, fd = pty.fork()
if pid == 0:
    os.execvp(args[0], args)
os.write(fd, (answer + "\n").encode())
out = b""
while True:
    try:
        chunk = os.read(fd, 4096)
    except OSError:
        break
    if not chunk:
        break
    out += chunk
_, status = os.waitpid(pid, 0)
sys.stdout.write(out.decode(errors="replace").replace("\r\n", "\n"))
sys.exit(os.WEXITSTATUS(status) if os.WIFEXITED(status) else 1)
PTY
}
if command -v python3 >/dev/null; then
  issue 88 CLOSED bug 'Closed, asked on a terminal'
  if output="$(on_terminal n bash "$script" 88)"; then fail "a closed issue answered no went ahead"; else expect "a closed issue asks on a terminal" "Issue 88 is closed. Make a worktree anyway?"; fi
  if exists .claude/worktrees/task-88; then fail "answering no made the worktree"; else echo "ok    answering no makes nothing"; fi
  output="$(on_terminal y bash "$script" 88)" || true
  same "answering yes makes it" "$(branch_of 88)" fix/88-closed-asked-on-a-terminal

  issue 143 OPEN bug 'Asked about a branch'
  issue 144 OPEN bug 'Its number is in a name'
  git branch --quiet feat/144-in-a-name origin/main
  if output="$(on_terminal n bash "$script" 143 144)"; then fail "a no about another branch went ahead"; else expect "a branch that may be another issue's asks on a terminal" "feat/144-in-a-name looks like issue 144's branch"; fi
  made_nothing "answering no to it" 143
  output="$(on_terminal y bash "$script" 143 144)" || true
  same "answering yes goes on" "$(list_of "$(branch_of 143)")" "143 144"

  asked="$(task 20)"; commit_in "$asked" work; pr 20 MERGED "$(pushed_head "$asked")"
  output="$(on_terminal n bash "$script" clean)"
  expect "clean on a terminal shows what it would remove" "would remove .*task-20 "
  expect "and asks" "Remove these? \[y/N\]"
  expect "answering no removes nothing" "Nothing removed\.$"
  if ! exists "$asked"; then fail "clean removed a worktree after a no"; fi
  output="$(on_terminal y bash "$script" clean)"
  expect "answering yes removes what it showed" "removed  *task-20  *chore/20-case  *PR #20 merged$"
  if exists "$asked"; then fail "clean kept a worktree after a yes"; fi
  output="$(on_terminal n bash "$script" clean --yes)"
  if grep -q "Remove these" <<<"$output"; then fail "clean --yes asked on a terminal"; else echo "ok    clean --yes doesn't ask"; fi
else
  echo "skip  terminal cases: python3 isn't installed"
fi

for bad in "" "clean --keep" "clean --nope" "clean --keep $tmp/nope" "new" "new 12 x" "a/b x" "probe" "12 --nope" \
  "12 --branch" "12 15 --nope" "12 15 x" "70 not..a..branch" "list extra" "--base" "--yes 45" "-x name" "clean --keep help"; do
  if wt $bad 2>/dev/null; then fail "'$bad' was accepted"; else echo "ok    '$bad' rejected"; fi
done

if exists .claude/worktrees/--yes || exists .claude/worktrees/-x; then fail "an option was taken for a worktree's name"; fi

[[ $failures -eq 0 ]] && echo "All cases passed"
exit "$failures"
