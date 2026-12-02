#!/bin/zsh -f
# Checks that activate and the line direnv-env.sh adds keep the identity across
# cd when direnv is involved, in throwaway folders: no live credentials or
# direnv approvals are used.
# Usage: activate.test.zsh [<rendered activate> <direnv-env.sh>]
# With no arguments, it checks the pair installed with it: the activate beside
# it and ~/.claude/hooks/direnv-env.sh, both found from where it is. From a
# chezmoi source neither is there, so pass both.

direnv=$(command -v direnv) || { print "skipped: direnv isn't installed"; exit 0; }
activate=${1:-${0:A:h}/activate}
hook=${2:-${0:A:h:h}/.claude/hooks/direnv-env.sh}
for f in $activate $hook; do
  [[ -f $f ]] || { print -r -- "FAIL $f isn't there: pass the rendered activate and direnv-env.sh"; exit 1 }
done
activate=${activate:A}
hook=${hook:A}
tmp=$(mktemp -d) && tmp=${tmp:A} || exit 1
trap 'rm -rf "$tmp"' EXIT

mkdir -p $tmp/{home,out,repo/.venv/bin,identity/shims}
cp $activate $tmp/identity/activate
for c in ssh gh tea op; do print '#!/bin/sh' >$tmp/identity/shims/$c; chmod +x $tmp/identity/shims/$c; done
cat >$tmp/repo/.envrc <<'EOF'
PATH_add .venv/bin
export GH_TOKEN=envrc SSH_AUTH_SOCK=envrc GIT_AUTHOR_NAME=envrc GH_CONFIG_DIR=envrc
EOF

export HOME=$tmp/home DIRENV_CONFIG=$tmp/direnv XDG_DATA_HOME=$tmp/data DIRENV_LOG_FORMAT=
export PATH=${direnv:h}:/usr/bin:/bin AGENT_IDENTITY_DIR=$tmp/identity
export GH_TOKEN=personal SSH_AUTH_SOCK=personal GIT_AUTHOR_NAME=personal GH_CONFIG_DIR=personal
unset DIRENV_DIR DIRENV_DIFF DIRENV_FILE DIRENV_WATCHES
$direnv allow $tmp/repo/.envrc

failed=0
check() { print -r -- "FAIL $1"; failed=1 }
sh -n $hook || check "sh -n $hook"
# A resumed session's folder: Claude Code gives each hook its own env file, and
# an older line sits in this hook's file and in a CwdChanged one.
old='_claude_direnv() { eval "$(direnv export zsh 2>/dev/null)"; }; _claude_direnv; chpwd_functions+=(_claude_direnv)'
s=$tmp/session
mkdir -p $s
print -r -- 'export KEEP=0' >$s/sessionstart-hook-0.sh
print -r -- $old >$s/sessionstart-hook-1.sh
print -rl -- 'export KEEP=1' $old >$s/cwdchanged-hook-0.sh
CLAUDE_ENV_FILE=$s/sessionstart-hook-1.sh sh $hook && CLAUDE_ENV_FILE=$s/sessionstart-hook-1.sh sh $hook
lines=$(cat $s/*-hook-*.sh | grep -c '_claude_direnv()')
(( lines == 1 )) || check "run twice in a resumed session, its env files hold $lines direnv lines"
[[ $(<$s/sessionstart-hook-1.sh) == *AGENT_IDENTITY_DIR* ]] || check "the hook's own env file lacks the current line"
[[ $(<$s/sessionstart-hook-0.sh) == 'export KEEP=0' && $(<$s/cwdchanged-hook-0.sh) == 'export KEEP=1' ]] ||
  check "the session's other env files hold more than their own lines"
[[ -z $(print -l $s/*.tmp(N)) ]] || check "temporary files left in the session folder"
cp $s/sessionstart-hook-1.sh $tmp/claude.env
zsh -n $tmp/claude.env || check "zsh -n on the line direnv-env.sh writes"

cat >$tmp/lib.zsh <<'EOF'
fail() { print -r -- "FAIL $*"; failed=1 }
failed=0
identity() {
  local c
  for c in ssh gh tea op; do
    [[ $(command -v $c) == $AGENT_IDENTITY_DIR/shims/$c ]] || fail "$1: $c is $(command -v $c)"
  done
  [[ ${PATH%%:*} == $AGENT_IDENTITY_DIR/shims ]] || fail "$1: PATH starts with ${PATH%%:*}"
  [[ -z ${GH_TOKEN-} && -z ${SSH_AUTH_SOCK-} ]] || fail "$1: GH_TOKEN or SSH_AUTH_SOCK is set"
  [[ $GIT_AUTHOR_NAME != (personal|envrc) && $GH_CONFIG_DIR == $AGENT_IDENTITY_DIR/gh ]] ||
    fail "$1: author $GIT_AUTHOR_NAME, gh config $GH_CONFIG_DIR"
}
venv() { [[ :$PATH: == *:$T/repo/.venv/bin:* ]] || fail "$1: the .envrc's PATH entry is missing" }
# The line direnv-env.sh adds, pasted after activate.
direnv_line() { . $T/claude.env }
hook_last() {
  local -a ours=(${(M)chpwd_functions:#_agent_identity_chpwd})
  (( $#ours == 1 )) && [[ ${chpwd_functions[-1]} == _agent_identity_chpwd ]] ||
    fail "$1: the hook is not registered once and last: $chpwd_functions"
}
trip() {
  cd $T/out; identity "$1, out"
  cd $T/repo; identity "$1, in"; venv "$1, in"
  cd $T/out; identity "$1, out again"
}
EOF

run() { T=$tmp zsh -f -c '. $T/lib.zsh; '"$1"'; exit $failed' || failed=1 }
load='cd $T/repo; eval "$(direnv export zsh 2>/dev/null)"'
act='. $AGENT_IDENTITY_DIR/activate'

run "$load; $act; direnv_line; trip 'started inside, direnv after activate'; hook_last 'direnv after activate'"
run "$load; direnv_line; $act; $act; trip 'started inside, direnv before activate'; hook_last 'direnv before activate'"
run "cd \$T/repo; $act; direnv_line; identity 'not loaded, at start'; venv 'not loaded, at start'; trip 'started inside, .envrc not loaded'; hook_last 'started inside, .envrc not loaded'"
run "cd \$T/out; $act; direnv_line; identity start; trip 'started outside'; hook_last 'started outside'"
run "$act; $act; hook_last 'sourced twice'"
run "$load; $act; direnv_line; set -eu; trip 'set -eu'; hook_last 'set -eu'"
run "$load; $act; direnv_line; setopt ksh_arrays; trip 'ksh_arrays'"

for shell in "bash -eu" "sh -eu"; do
  out=$(T=$tmp ${=shell} -c '. $AGENT_IDENTITY_DIR/activate && . $AGENT_IDENTITY_DIR/activate && cd $T/out && command -v ssh' 2>&1)
  [[ $out == $AGENT_IDENTITY_DIR/shims/ssh ]] || { print -r -- "FAIL $shell: $out"; failed=1 }
done

(( failed )) || print "ok"
exit $failed
