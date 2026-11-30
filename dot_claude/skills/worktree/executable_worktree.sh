#!/usr/bin/env bash
# One worktree per task under <primary checkout>/.claude/worktrees/, made from any checkout so no session has to move.
# Usage: worktree.sh new <issue|name> <branch> | prepare | list | clean [--yes] [--keep <path>]...
# The forge and repo come from origin, the base from origin/HEAD. Overrides: WORKTREE_FORGE (github|gitea),
# WORKTREE_REPO (owner/repo), WORKTREE_BASE (e.g. origin/develop), TEA_LOGIN (tea login for Gitea).
# A PR doesn't exist when a worktree is created, so worktrees are named by issue and matched to PRs by branch.
set -euo pipefail

AGENT_MIN_AGE_MINUTES=$((24 * 60))

die() { echo "worktree.sh: $*" >&2; exit 1; }

primary="$(git worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')"
[[ -n $primary ]] || die "not inside a git repository"
origin_url="$(git -C "$primary" remote get-url origin 2>/dev/null)" || die "no origin remote"

REPO="${WORKTREE_REPO:-$(sed -E 's#^[a-z+]+://[^/]+/##; s#^[^@/]+@[^:]+:##; s#\.git$##' <<<"$origin_url")}"
host="$(sed -E 's#^[a-z+]+://([^@/]*@)?([^/:]+).*#\2#; s#^[^@/]+@([^:]+):.*#\1#' <<<"$origin_url")"
if [[ -n ${WORKTREE_FORGE:-} ]]; then FORGE="$WORKTREE_FORGE"
elif [[ $host == github.com ]]; then FORGE=github
else FORGE=gitea
fi
base="${WORKTREE_BASE:-$(git -C "$primary" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null || echo origin/main)}"

worktrees() {
  git worktree list --porcelain | awk '
    /^worktree / { path = substr($0, 10); branch = "-"; state = "-" }
    /^branch /   { branch = substr($0, 19) }
    /^locked/    { state = "locked" }
    /^prunable/  { state = "prunable" }
    /^$/         { print path "\t" branch "\t" state }'
}

ensure_ignored() {
  mkdir -p "$primary/.claude/worktrees"
  if ! git -C "$primary" check-ignore -q .claude/worktrees; then
    local exclude
    exclude="$(git -C "$primary" rev-parse --path-format=absolute --git-common-dir)/info/exclude"
    mkdir -p "$(dirname "$exclude")"
    echo "/.claude/worktrees/" >>"$exclude"
    echo "Ignored .claude/worktrees/ in $exclude" >&2
  fi
}

ignored() { git -C "$primary" --literal-pathspecs ls-files -z --others --ignored --exclude-standard "$@"; }

# Filters NUL-separated paths by the rules in <dir>, an empty repo, so the checkout's own .gitignore files can't interfere.
matching() { git -C "$1" -c core.excludesFile=/dev/null check-ignore -z --stdin || [[ $? -eq 1 ]]; }

# Claude Code's test for listing a wholly ignored folder: a line goes into it, or may once its wildcard is expanded.
# Only these folders are listed, so a bare name such as .env neither walks node_modules nor copies from it.
line_enters() {
  local folder="$1" line literal
  while IFS= read -r line || [[ -n $line ]]; do
    line="${line#/}"
    literal="${line%%[*?[]*}"
    if [[ $line == "$folder"* ]]; then return 0; fi
    if [[ -n $literal && $literal != "$line" && $folder == "$literal"* ]]; then return 0; fi
  done <"$2"
  return 1
}

# The git-ignored files that .worktreeinclude matches by gitignore rules, NUL-separated.
included_files() {
  local list="$primary/.worktreeinclude" work entry
  [[ -f $list ]] || return 0
  work="$(mktemp -d)"
  git init --quiet --template= "$work/rules"
  mkdir -p "$work/rules/.git/info"
  cp "$list" "$work/rules/.git/info/exclude"
  : >"$work/files"
  : >"$work/enter"
  : >"$work/rest"
  ignored --directory >"$work/listed"
  while IFS= read -r -d '' entry; do
    if [[ $entry != */ ]]; then printf '%s\0' "$entry" >>"$work/files"
    elif line_enters "$entry" "$work/rules/.git/info/exclude"; then printf '%s\0' "$entry" >>"$work/enter"
    else printf '%s\0' "$entry" >>"$work/rest"
    fi
  done <"$work/listed"
  matching "$work/rules" <"$work/rest" >>"$work/enter"
  while IFS= read -r -d '' entry; do
    ignored -- "$entry" >>"$work/files"
  done <"$work/enter"
  matching "$work/rules" <"$work/files"
  rm -rf "$work"
}

behind_symlink() {
  local path="$1" rest="$2"
  while [[ $rest == */* ]]; do
    path+="/${rest%%/*}"
    rest="${rest#*/}"
    if [[ -L $path ]]; then return 0; fi
  done
  return 1
}

copy_included() {
  local dest="$1" rel
  included_files | while IFS= read -r -d '' rel; do
    if [[ ! -f $primary/$rel || -L $primary/$rel || -e $dest/$rel || -L $dest/$rel ]]; then continue; fi
    if behind_symlink "$dest" "$rel"; then
      echo "Skipped $rel: it's behind a symlink in the worktree" >&2
    elif mkdir -p "$(dirname "$dest/$rel")" && cp -p "$primary/$rel" "$dest/$rel"; then
      echo "Copied $rel" >&2
    else
      echo "Couldn't copy $rel" >&2
    fi
  done
}

# What a worktree needs beyond its checkout, however it was made. Prints its path last.
set_up() {
  copy_included "$1"
  echo "$1"
}

cmd_new() {
  [[ $# -eq 2 ]] || die "usage: new <issue|name> <branch>"
  local name="${1#\#}" branch="$2" issue="" path existing other
  [[ $name =~ ^[A-Za-z0-9._-]+$ ]] || die "not an issue number or name: $1"
  if [[ $name =~ ^[0-9]+$ ]]; then issue="$name" name="task-$name"; fi
  path="$primary/.claude/worktrees/$name"

  git -C "$primary" fetch --quiet origin
  ensure_ignored

  if [[ -n $issue ]] && ! git show-ref --quiet --verify "refs/heads/$branch" \
    && ! git show-ref --quiet --verify "refs/remotes/origin/$branch"; then
    # awk reads to the end. head would close the pipe on the second for-each-ref, and pipefail then ends the script
    # with SIGPIPE before it has said anything.
    other="$( {
      git for-each-ref --format='%(refname:lstrip=2)' "refs/heads/*/$issue-*"
      git for-each-ref --format='%(refname:lstrip=3)' "refs/remotes/origin/*/$issue-*"
    } | awk 'NR == 1')"
    if [[ -n $other ]]; then
      echo "Issue $issue already has branch $other; using it instead of $branch" >&2
      branch="$other"
    fi
  fi

  existing="$(worktrees | awk -F'\t' -v p="$path" -v b="$branch" '$1 == p || $2 == b { print $1; exit }')"
  if [[ -n $existing && ! -d $existing ]]; then
    die "$existing is registered for $branch but its directory is missing. If it's gone for good, run git worktree prune (unlock it first if it's locked), then retry."
  elif [[ -n $existing ]]; then
    echo "Reusing $existing" >&2
    path="$existing"
  elif git show-ref --quiet --verify "refs/heads/$branch"; then
    git worktree add --quiet "$path" "$branch"
  elif git show-ref --quiet --verify "refs/remotes/origin/$branch"; then
    git worktree add --quiet --track -b "$branch" "$path" "origin/$branch"
  else
    git worktree add --quiet --no-track -b "$branch" "$path" "$base"
  fi

  set_up "$path"
}

# Moves a fresh branch to the base. A branch with commits of its own, merged or not, stays where it is: clean matches a
# merged branch by its head.
fast_forward() {
  local path="$1" branch ahead behind own
  branch="$(git -C "$path" branch --show-current)"
  if [[ -z $branch ]]; then echo "Not fast-forwarded: detached HEAD" >&2; return; fi
  if [[ -n $(git -C "$path" status --porcelain) ]]; then
    echo "Left $branch where it is: uncommitted changes" >&2
    return
  fi

  load_merged_heads
  ahead="$(git -C "$path" rev-list --count "$base..HEAD")"
  behind="$(git -C "$path" rev-list --count "HEAD..$base")"
  own="$(git -C "$path" rev-list --count HEAD --not "${main_refs[@]}")"
  if [[ $ahead -eq 0 && $behind -eq 0 ]]; then
    echo "$branch is level with $base" >&2
  elif [[ $own -gt 0 ]]; then
    echo "Left $branch where it is: $own commit(s) of its own" >&2
  elif grep -qx "$(git -C "$path" rev-parse HEAD)" <<<"$merged_heads" && [[ $(history_of "$branch") != fresh ]]; then
    echo "Left $branch where it is: already merged into ${base#origin/}" >&2
  elif [[ $ahead -gt 0 ]]; then
    echo "Left $branch where it is: it starts from local ${base#origin/}, $ahead commit(s) ahead of $base" >&2
  elif git -C "$path" merge --quiet --ff-only --no-overwrite-ignore "$base" >&2; then
    echo "Fast-forwarded $branch to $base, $behind commit(s)" >&2
  else
    echo "Left $branch where it is: git couldn't fast-forward it to $base" >&2
  fi
}

cmd_prepare() {
  [[ $# -eq 0 ]] || die "usage: prepare"
  local path
  if [[ $(git rev-parse --path-format=absolute --git-dir) == "$(git rev-parse --path-format=absolute --git-common-dir)" ]]; then
    die "prepare runs in a task's worktree, and this is the primary checkout"
  fi
  path="$(git rev-parse --show-toplevel)"

  git -C "$primary" fetch --quiet origin
  echo "Fetched origin" >&2
  fast_forward "$path"
  set_up "$path"
}

# One TSV row per PR: number, OPEN|CLOSED|MERGED, head branch, head commit.
pr_rows() {
  if [[ $FORGE == github ]]; then
    gh pr list --repo "$REPO" --state all --limit 1000 --json number,state,headRefName,headRefOid \
      --jq '.[] | [.number, .state, .headRefName, .headRefOid] | @tsv'
    return
  fi
  local page rows
  for ((page = 1; page <= 100; page++)); do
    rows="$(tea api ${TEA_LOGIN:+--login "$TEA_LOGIN"} "/repos/$REPO/pulls?state=all&limit=50&page=$page" \
      | jq -r '.[] | [.number, (if .merged then "MERGED" elif .state == "open" then "OPEN" else "CLOSED" end), .head.ref, .head.sha] | @tsv')" \
      || return 1
    [[ -n $rows ]] || return 0
    echo "$rows"
  done
}

# Heads merged with --no-ff are the non-first parents of merge commits on the base, locally or on origin.
load_merged_heads() {
  main_refs=("$base")
  if git show-ref --quiet --verify "refs/heads/${base#origin/}"; then main_refs+=("${base#origin/}"); fi
  merged_heads="$(git rev-list --merges --parents "${main_refs[@]}" | cut -d' ' -f3- | tr ' ' '\n')"
}

# Whether a branch ever had commits of its own, from its reflog: worked, fresh or unknown. A head on the merged list
# isn't proof of a merge: a branch just made from origin's tip sits on one when the local base has merged origin.
# Only "worked" lets clean remove it, since a wrong keep costs a folder and a wrong remove costs work.
history_of() {
  local log
  log="$(git reflog show --format=%gs "refs/heads/$1" 2>/dev/null)" || log=""
  if [[ -z $log ]]; then echo unknown
  elif grep -qE "^(commit|cherry-pick|revert|am)( \\(|:)|^branch: Created from (refs/remotes/)?origin/$1\$" <<<"$log"; then echo worked
  elif ! grep -qvE '^(branch: Created from |merge .*: Fast-forward$|pull.*: Fast-forward$)' <<<"$log"; then echo fresh
  else echo unknown
  fi
}

# Worktrees Workbench made, one TSV row each: path, agent name, idle or busy. Empty where Workbench isn't running.
load_workbench() {
  workbench=""
  if command -v bench >/dev/null && command -v jq >/dev/null; then
    workbench="$(bench status --json 2>/dev/null </dev/null | jq -r '.agents[]? | select(.kind == "agent")
      | [.path, .name, (if any(.sessions[]?; .state != "idle") then "busy" else "idle" end)] | @tsv' 2>/dev/null)" || workbench=""
  fi
}

load_remote_state() {
  git -C "$primary" fetch --quiet origin
  remote_heads="$(git ls-remote --heads origin)" || die "can't read origin"
  prs="$(pr_rows)" || die "can't read PRs from $FORGE ($REPO)"
  load_merged_heads
  load_workbench
  open_files="$(lsof -n -P -Fpcn 2>/dev/null | awk '
    /^p/ { pid = substr($0, 2) }
    /^c/ { cmd = substr($0, 2) }
    /^n/ { print cmd "(" pid ")\t" substr($0, 2) }')" || true
  [[ -n $open_files ]] || die "lsof returned nothing, so running processes can't be ruled out"
}

processes_in() {
  awk -F'\t' -v w="$1" '($2 == w || index($2, w "/") == 1) && !seen[$1]++ && n++ < 3 { printf "%s ", $1 }' <<<"$open_files"
}

# Newest PR for the branch, or an open one if any exists. Sets pr_number, pr_state, pr_head.
find_pr() {
  local line
  pr_number="" pr_state="" pr_head=""
  line="$(awk -F'\t' -v b="$1" '$3 == b && (!n++ || $2 == "OPEN") { line = $0 } END { print line }' <<<"$prs")"
  IFS=$'\t' read -r pr_number pr_state _ pr_head <<<"$line" || true
}

# Sets verdict (remove|keep), reason, pr_label and status for one worktree, and via_workbench to its agent's name
# when Workbench has to do the removing.
judge() {
  local path="$1" branch="$2" state="$3" created ahead processes agent="" agent_state=""
  verdict=keep reason="" pr_label="-" status="-" via_workbench=""

  if [[ $path == "$primary" ]]; then reason="primary checkout"; return; fi
  if [[ $state == prunable ]]; then reason="directory is gone (git worktree prune)"; return; fi
  if [[ ! -d $path ]]; then
    reason="directory unavailable"
    if [[ $state == locked ]]; then reason="locked, $reason"; fi
    return
  fi

  find_pr "$branch"
  if [[ -n $pr_number ]]; then pr_label="#$pr_number $pr_state"; fi

  local dirty=""
  dirty="$(git -C "$path" status --porcelain)"
  if [[ -n $dirty ]]; then
    status="dirty"
  elif [[ $branch != "-" ]]; then
    local unpushed
    unpushed="$(git rev-list --count "$branch" --not --remotes=origin)"
    if [[ $unpushed -gt 0 ]]; then status="$unpushed local-only"; else status="clean"; fi
  fi

  # Outside .claude/worktrees, only Workbench's worktrees are judged: it can remove them, row and all. The rest were
  # made by hand.
  if [[ $path != "$primary/.claude/worktrees/"* ]]; then
    IFS=$'\t' read -r _ agent agent_state < <(awk -F'\t' -v p="$path" '$1 == p' <<<"$workbench") || true
    if [[ -z $agent ]]; then reason="outside .claude/worktrees"; return; fi
  fi
  if [[ $state == locked ]]; then reason="locked"; return; fi
  if [[ $branch == "-" ]]; then reason="detached HEAD"; return; fi
  if [[ -n $dirty ]]; then reason="uncommitted changes"; return; fi
  if [[ -n $agent ]]; then
    # Its own tab holds files open there, so the agent's state stands in for the process check.
    if [[ $agent_state != idle ]]; then reason="its Workbench agent is working"; return; fi
  else
    processes="$(processes_in "$path")"
    if [[ -n $processes ]]; then reason="in use by ${processes% }"; return; fi
  fi

  if [[ $branch == worktree-agent-* ]]; then
    ahead="$(git rev-list --count "$base..$branch")"
    # git writes commondir once, when it makes the worktree; the admin dir's own mtime moves with every index write.
    created="$(git -C "$path" rev-parse --absolute-git-dir)/commondir"
    if [[ $ahead -gt 0 ]]; then reason="agent branch $ahead ahead of $base"
    elif grep -q "refs/heads/$branch\$" <<<"$remote_heads"; then reason="agent branch was pushed"
    elif [[ -n $(find "$created" -mmin "-$AGENT_MIN_AGE_MINUTES") ]]; then reason="agent worktree under 24h old"
    else verdict=remove reason="stale agent worktree"
    fi
    return
  fi

  case "$pr_state" in
    "")
      if ! grep -qx "$(git rev-parse "$branch")" <<<"$merged_heads"; then
        reason="no PR"
      else
        case "$(history_of "$branch")" in
          worked) verdict=remove reason="merged into ${base#origin/} with --no-ff" ;;
          fresh) reason="no commits of its own" ;;
          *) reason="its reflog can't say whether it was worked on" ;;
        esac
      fi
      ;;
    OPEN) reason="PR #$pr_number open" ;;
    CLOSED) reason="PR #$pr_number closed unmerged" ;;
    MERGED)
      if [[ $(git rev-parse "$branch") == "$pr_head" ]]; then
        verdict=remove reason="PR #$pr_number merged"
      else
        reason="branch has commits outside merged PR #$pr_number"
      fi
      ;;
    *) reason="unknown PR state $pr_state" ;;
  esac
  if [[ $verdict == remove && -n $agent ]]; then via_workbench="$agent" reason+=", through Workbench"; fi
}

display_path() { echo "${1#"$(dirname "$primary")/"}"; }

# Takes a worktree's path as list and clean show it, absolute, relative, or from inside it, and prints it as git lists it.
listed_path() {
  local arg="${1/#\~/$HOME}" listed candidate top
  listed="$(worktrees | cut -f1)"
  for candidate in "$arg" "$(dirname "$primary")/$arg"; do
    candidate="${candidate%/}"
    if grep -qxF -- "$candidate" <<<"$listed"; then echo "$candidate"; return; fi
    top="$(git -C "$candidate" rev-parse --show-toplevel 2>/dev/null)" || continue
    if grep -qxF -- "$top" <<<"$listed"; then echo "$top"; return; fi
  done
  die "--keep $1: not a worktree of this repo"
}

cmd_list() {
  load_remote_state
  {
    printf 'WORKTREE\tBRANCH\tPR\tSTATUS\tSIZE\tVERDICT\n'
    while IFS=$'\t' read -r path branch state <&3; do
      judge "$path" "$branch" "$state"
      local size="-"
      if [[ -d $path ]]; then size="$(du -sh "$path" | cut -f1 | tr -d ' ')"; fi
      printf '%s\t%s\t%s\t%s\t%s\t%s: %s\n' "$(display_path "$path")" "$branch" "$pr_label" "$status" "$size" "$verdict" "$reason"
    done 3< <(worktrees)
  } | column -t -s $'\t'
}

cmd_clean() {
  local yes="" spared="" kept
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --yes) yes=1 ;;
      --keep)
        [[ $# -ge 2 ]] || die "usage: clean [--yes] [--keep <path>]..."
        kept="$(listed_path "$2")"
        spared+="$kept"$'\n'
        shift
        ;;
      *) die "usage: clean [--yes] [--keep <path>]..." ;;
    esac
    shift
  done
  load_remote_state

  local removed=0 refusal
  while IFS=$'\t' read -r path branch state <&3; do
    judge "$path" "$branch" "$state"
    # A session that has just left a worktree holds nothing open there, so the in-use check can't protect it.
    if grep -qxF -- "$path" <<<"$spared"; then verdict=keep reason="named by --keep"; fi
    if [[ $verdict == keep ]]; then
      echo "keep    $(display_path "$path"): $reason"
    elif [[ -z $yes ]]; then
      echo "would remove $(display_path "$path") and branch $branch: $reason"
    elif [[ -n $via_workbench ]]; then
      # Workbench removes the worktree, the merged branch and its own row; git alone would leave a dead row.
      if refusal="$(bench remove "$via_workbench" 2>&1 </dev/null)"; then
        echo "removed $(display_path "$path") and branch $branch: $reason"
        removed=$((removed + 1))
      else
        echo "keep    $(display_path "$path"): Workbench refused: $(sed -n 1p <<<"$refusal")"
      fi
    else
      git worktree remove "$path"
      git branch --quiet -D "$branch"
      echo "removed $(display_path "$path") and branch $branch: $reason"
      removed=$((removed + 1))
    fi
  done 3< <(worktrees)
  if [[ -n $yes ]]; then echo "$removed removed"; else echo "Dry run: nothing removed. Pass --yes to remove."; fi
}

case "${1:-}" in
  new) shift; cmd_new "$@" ;;
  prepare) shift; cmd_prepare "$@" ;;
  list) cmd_list ;;
  clean) shift; cmd_clean "$@" ;;
  *) die "usage: new <issue|name> <branch> | prepare | list | clean [--yes] [--keep <path>]..." ;;
esac
