#!/bin/zsh -f
# Checks that activate keeps the identity across cd when direnv is involved, in
# throwaway folders: no live credentials, direnv approvals or home files are used.
# Usage: activate.test.zsh [<rendered activate>]   (default: the one beside this)

direnv=$(command -v direnv) || { print "skipped: direnv isn't installed"; exit 0; }
activate=${1:-${0:A:h}/activate}
activate=${activate:A}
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
# The line ~/.claude/hooks/direnv-env.sh adds, pasted after activate.
direnv_line() { _claude_direnv() { eval "$(direnv export zsh 2>/dev/null)" }; _claude_direnv; chpwd_functions+=(_claude_direnv) }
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

failed=0
run() { T=$tmp zsh -f -c '. $T/lib.zsh; '"$1"'; exit $failed' || failed=1 }
load='cd $T/repo; eval "$(direnv export zsh 2>/dev/null)"'
act='. $AGENT_IDENTITY_DIR/activate'

run "$load; $act; direnv_line; trip 'started inside, direnv after activate'; hook_last 'direnv after activate'"
run "$load; direnv_line; $act; $act; trip 'started inside, direnv before activate'; hook_last 'direnv before activate'"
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
