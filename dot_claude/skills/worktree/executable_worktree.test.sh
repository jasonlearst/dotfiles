#!/usr/bin/env bash
# Exercises worktree.sh in a throwaway clone, once per forge, with `gh`, `tea` and `bench` stubbed so no real PR or
# Workbench is involved.
set -euo pipefail

if [[ -z ${WORKTREE_FORGE:-} ]]; then
  status=0
  for forge in github gitea; do
    echo "== $forge"
    WORKTREE_FORGE=$forge "$0" || status=1
  done
  exit "$status"
fi

script="$(cd "$(dirname "$0")" && pwd)/worktree.sh"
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
printf '#!/bin/sh\ncat "%s"\n' "$pr_rows" >"$tmp/bin/gh"
cat >"$tmp/bin/tea" <<EOF
#!/bin/sh
case "\$*" in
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
chmod +x "$tmp/bin/gh" "$tmp/bin/tea" "$tmp/bin/bench"

task() { "$script" new "$1" "chore/$1-case" 2>/dev/null; }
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
output="$("$script" clean)"
expect "dry run names the merged worktree" "would remove .*task-1 "
expect "dry run says nothing was removed" "Dry run"
if [[ $(git worktree list | wc -l) != "$before" ]]; then fail "dry run removed something"; fi

output="$("$script" clean --yes --keep "$just_left/" --keep repo/.claude/worktrees/task-16)"
echo "$output" | sed 's/^/      /'
expect "primary kept" "keep .*repo: primary checkout"
expect "merged PR removed" "removed .*task-1 and branch chore/1-case: PR #1 merged"
expect "open PR kept" "task-2: PR #2 open"
expect "closed PR kept" "task-3: PR #3 closed unmerged"
expect "no PR kept" "task-4: no PR"
expect "dirty kept" "task-5: uncommitted changes"
expect "unpushed commits kept" "task-6: branch has commits outside merged PR #6"
expect "brand-new worktree kept" "task-7: no PR"
expect "running process kept" "task-8: in use by sleep"
expect "worktree named by --keep kept" "task-9: named by --keep"
expect "second --keep, as clean shows it, kept" "task-16: named by --keep"
expect "stale agent removed" "removed .*agent-stale"
expect "fresh agent kept" "agent-fresh: agent worktree under 24h old"
expect "agent with commits kept" "agent-ahead: agent branch 1 ahead"
expect "pushed agent kept" "agent-pushed: agent branch was pushed"
expect "worktree outside .claude/worktrees kept" "elsewhere: outside .claude/worktrees"
expect "local --no-ff merge removed" "removed .*task-14 and branch chore/14-case: merged into main with --no-ff"
expect "unmerged branch without a PR kept" "task-15: no PR"

if exists "$merged" || git show-ref --quiet refs/heads/chore/1-case; then fail "merged worktree or branch survived"; fi
if ! exists "$open" || ! exists "$brand_new"; then fail "a kept worktree is gone"; fi

occupied="$(task 10)"; commit_in "$occupied" work; pr 10 MERGED "$(pushed_head "$occupied")"
output="$(cd "$occupied" && "$script" clean --yes)"
expect "worktree the script runs in kept" "task-10: in use by"
expect "--keep lasts one run" "removed .*task-9 "
expect "every --keep lasts one run" "removed .*task-16 "
if ! exists "$occupied"; then fail "the worktree the script ran in is gone"; fi

output="$(cd "$occupied" && "$script" new 11 chore/11-case 2>/dev/null)"
expect "new from a worktree lands under the primary" "^$tmp/repo/.claude/worktrees/task-11$"

output="$("$script" new 2 chore/2-case 2>&1)"
expect "existing issue worktree reused" "Reusing .*task-2"

git branch --quiet fix/12-old-name origin/main
git push --quiet origin fix/12-old-name
git branch --quiet -D fix/12-old-name
output="$("$script" new 12 feat/12-new-name 2>&1)"
expect "issue's existing remote branch reused" "already has branch fix/12-old-name"
if [[ $(git -C .claude/worktrees/task-12 branch --show-current) == fix/12-old-name ]]; then echo "ok    task-12 is on the old branch"; else fail "task-12 is on the wrong branch"; fi

git branch --quiet chore/130-other origin/main
output="$("$script" new 13 chore/13-case 2>&1)"
if grep -q "already has branch" <<<"$output"; then fail "issue 13 matched issue 130's branch"; else echo "ok    issue 13 ignores issue 130's branch"; fi

output="$("$script" new probe docs/probe 2>/dev/null)"
expect "named worktree for non-issue work" "^$tmp/repo/.claude/worktrees/probe$"

gone="$(task 17)"
rm -rf "$gone"
if output="$("$script" new 17 chore/17-case 2>&1)"; then fail "new reused a missing worktree: $output"; else expect "new refuses a missing worktree" "directory is missing"; fi
git worktree prune
output="$("$script" new 17 chore/17-case 2>/dev/null)"
if [[ -d $output ]]; then echo "ok    new works again after prune"; else fail "new after prune gave '$output'"; fi

unmounted="$(task 18)"
git worktree lock "$unmounted"
mv "$unmounted" "$tmp/unmounted"
if output="$("$script" list 2>&1)"; then echo "ok    list survives a locked worktree whose directory is unavailable"; else fail "list failed: $output"; fi
expect "unavailable locked worktree kept" "task-18 .*keep: locked, directory unavailable"
if [[ $(wc -l <<<"$output") -eq $(($(git worktree list | wc -l) + 1)) ]]; then echo "ok    list goes on past it"; else fail "list stopped early"; fi
mv "$tmp/unmounted" "$unmounted"

same() { if [[ $2 == "$3" ]]; then echo "ok    $1"; else fail "$1: expected '$3', got '$2'"; fi; }
git_quiet() { git -c user.name=test -c user.email=test@example.com "$@" >/dev/null 2>&1; }

# A second clone, so these cases can move origin's default branch without touching the first one's worktrees.
git clone --quiet "$tmp/origin.git" "$tmp/other" 2>/dev/null
advance_origin() { git_quiet -C "$tmp/other" pull --ff-only && git_quiet -C "$tmp/other" commit --allow-empty -m "$1" && git_quiet -C "$tmp/other" push origin HEAD:main; }
outside() { git worktree add --quiet --no-track -b "$2" "$tmp/outside/$1" "${3:-origin/main}" && echo "$tmp/outside/$1"; }
prepare() { (cd "$1" && "$script" prepare 2>&1); }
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

new_wt="$("$script" new 33 chore/33-case 2>/dev/null)"
new_before="$(head_of "$new_wt") $(git -C "$new_wt" status --porcelain --ignored) $(ls -AlR "$new_wt" | cksum)"
output="$(prepare "$new_wt")"
expect "prepare finds new's worktree level with the base" "^chore/33-case is level with origin/main$"
same "prepare changes nothing on a worktree new made" "$(head_of "$new_wt") $(git -C "$new_wt" status --porcelain --ignored) $(ls -AlR "$new_wt" | cksum)" "$new_before"
if grep -q '^Copied' <<<"$output"; then fail "prepare copied into a worktree new made"; else echo "ok    prepare copies nothing new already copied"; fi

if output="$("$script" prepare 2>&1)"; then fail "prepare ran in the primary checkout"; else expect "prepare refuses the primary checkout" "primary checkout"; fi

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

if output="$(cd "$new_wt" && "$script" prepare extra 2>&1)"; then fail "prepare accepted an argument"; else expect "prepare takes no arguments" "usage: prepare"; fi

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

match_new="$("$script" new 40 chore/40-case 2>/dev/null)"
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
if output="$("$script" new 19 feat/19-new-name 2>&1)"; then
  expect "an issue's branch that is both local and on origin is reused" "already has branch fix/19-old-name"
else
  fail "new stopped with $? for an issue whose branch is both local and on origin: $output"
fi

# The local main, ahead of origin by its own merges, now merges origin: origin's tip becomes a merged head.
git fetch --quiet origin
git_quiet merge --no-ff -m "Merge origin/main" origin/main
same "the local main merged origin" "$(git rev-parse 'HEAD^2')" "$(git rev-parse origin/main)"
on_merged_head="$("$script" new 50 chore/50-case 2>/dev/null)"
output="$("$script" clean)"
expect "a fresh branch on a merged head is kept" "keep .*task-50: no commits of its own"
git push --quiet origin main
output="$("$script" clean)"
expect "and still kept once that merge is pushed" "keep .*task-50: no commits of its own"

advance_origin "after the local merge"
output="$(prepare "$on_merged_head")"
expect "prepare fast-forwards a fresh branch that sat on a merged head" "^Fast-forwarded chore/50-case to origin/main"
git_quiet merge --no-ff -m "Merge origin/main again" origin/main
same "the fast-forwarded head is a merged head again" "$(git rev-parse 'HEAD^2')" "$(head_of "$on_merged_head")"
output="$("$script" clean)"
expect "a fresh branch that prepare fast-forwarded is kept" "keep .*task-50: no commits of its own"

commit_in "$on_merged_head" "work on 50"
git_quiet merge --no-ff -m "Merge chore/50-case" chore/50-case
output="$("$script" clean)"
expect "once it has work of its own and is merged, it goes" "would remove .*task-50 and branch chore/50-case: merged into main with --no-ff"
rm "$(git rev-parse --path-format=absolute --git-common-dir)/logs/refs/heads/chore/50-case"
output="$("$script" clean)"
expect "a merged branch whose reflog is missing is kept" "keep .*task-50: its reflog can't say"

wb_wt="$(outside workbench feat/70-case)"
commit_in "$wb_wt" work
printf '70\tMERGED\tfeat/70-case\t%s\n' "$(pushed_head "$wb_wt")" >>"$pr_rows"
agents() { jq -n --arg p "$wb_wt" --arg s "$1" '{agents: [{kind: "project", name: "repo", path: "x", sessions: []},
  {kind: "agent", name: "feat/70-case", path: $p, sessions: [{state: $s}]}]}' >"$tmp/bench-agents.json"; }
agents working
output="$("$script" clean)"
expect "a Workbench worktree whose agent is working is kept" "keep .*workbench: its Workbench agent is working"
agents idle
output="$("$script" clean)"
expect "a merged Workbench worktree is offered for removal" "would remove .*workbench and branch feat/70-case: PR #70 merged, through Workbench"
touch "$tmp/bench-refuse"
output="$("$script" clean --yes)"
expect "Workbench's refusal is passed on, and the worktree kept" "keep .*workbench: Workbench refused: feat/70-case has commits that aren't pushed"
if ! exists "$wb_wt"; then fail "a worktree Workbench refused to remove is gone"; fi
rm "$tmp/bench-refuse"
output="$("$script" clean --yes)"
expect "a merged Workbench worktree is removed through Workbench" "removed .*workbench and branch feat/70-case: PR #70 merged, through Workbench"
same "by the agent's name" "$(tail -n 1 "$tmp/bench.log")" feat/70-case
if exists "$wb_wt"; then fail "the Workbench worktree is still there"; fi
echo '{"agents": []}' >"$tmp/bench-agents.json"

# A base other than origin's default branch, as a repo's Tasks section can name.
git_quiet -C "$tmp/other" pull --ff-only
git_quiet -C "$tmp/other" checkout -b develop
git_quiet -C "$tmp/other" commit --allow-empty -m "only on develop"
git_quiet -C "$tmp/other" push origin develop
git fetch --quiet origin
default_wt="$("$script" new 60 chore/60-case 2>/dev/null)"
develop_wt="$(WORKTREE_BASE=origin/develop "$script" new 61 chore/61-case 2>/dev/null)"
same "new starts from origin's default branch" "$(head_of "$default_wt")" "$(git rev-parse origin/main)"
same "WORKTREE_BASE makes new start from that branch" "$(head_of "$develop_wt")" "$(git rev-parse origin/develop)"
commit_in "$develop_wt" "work for develop"
git -C "$develop_wt" push --quiet origin HEAD
git_quiet -C "$tmp/other" fetch origin
git_quiet -C "$tmp/other" merge --no-ff -m "Merge chore/61-case" origin/chore/61-case
git_quiet -C "$tmp/other" push origin develop
output="$("$script" clean)"
expect "without WORKTREE_BASE, a merge into another base isn't seen" "keep .*task-61: no PR"
output="$(WORKTREE_BASE=origin/develop "$script" clean)"
expect "with it, clean judges merges by that base" "would remove .*task-61 and branch chore/61-case: merged into develop with --no-ff"

for bad in "clean --keep" "clean --nope" "clean --keep $tmp/nope" "new" "new a/b x"; do
  if "$script" $bad 2>/dev/null; then fail "'$bad' was accepted"; else echo "ok    '$bad' rejected"; fi
done

[[ $failures -eq 0 ]] && echo "All cases passed"
exit "$failures"
