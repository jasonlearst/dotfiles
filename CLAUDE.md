# dotfiles

The chezmoi source for the owner's dotfiles, applied on macOS, Linux and WSL, on personal and work machines. `README.md` covers installing; `IMPROVEMENTS.md` is the backlog.

## Tasks

The facts `/file-issue`, `/worktree` and `/task` need about this repo. The process lives in those skills.

- **Forge:** GitHub `jasonlearst/dotfiles`.
- **Assign:** no.
- **Visibility:** public, and so is every tracked file. Git's name and email come from chezmoi data (`.user`, `.email`, prompted by `.chezmoi.toml.tmpl`), and the ssh config's personal hosts are age-encrypted (`README.md`, Personal hosts), so no addresses or host names land in the repo. Don't name them in a plaintext file or a commit message.
- **Labels:** `bug`, `enhancement`, `chore`.
- **CI:** `.github/workflows/check.yml` runs `./check` on Linux and macOS for each pull request and each push to `main`.
- **Checks:**
  1. **Fast**, every task, from the worktree root:
     - `./check`, about two minutes, most of it the worktree skill's test. It renders the branch for a personal and a work Mac, Linux on amd64 and arm64, WSL and a work Linux machine, checks the syntax of every script, lints with shellcheck and actionlint, and runs every test, all in throwaway homes. A new test goes in `tests/`, taking the source as its argument, or beside the script it tests, named `*.test.*`; `./check` finds both.
     - `chezmoi -S "$PWD" diff <target>…` for each target the change touches, such as `~/.config/fish/config.fish`, shows what applying the branch would change. `chezmoi diff <target>…` without `-S` shows the same for `main`; compare the two so drift already on this Mac isn't taken for the branch's change.
  2. **Owner**, the owner tier.
- **Owner tier:** anything seen only in a live app or on another machine. Tag those criteria `[owner]` and name the machine. No runbook.
  - On this Mac: the shell prompt, abbreviations and keybindings, tmux, nvim and vim, Ghostty, macOS defaults, and `run_onchange_` scripts (which install packages). The owner applies the branch's targets with `chezmoi -S <worktree> apply <target>…`, then opens a new shell or app. That leaves the home dir ahead of `main` until the merge; `chezmoi apply <target>…` from `main` puts it back if the branch is dropped.
  - On Linux, WSL or a work machine: `./check` renders for each, so only behaviour seen live is left. The owner clones the PR's branch there, `git clone -b <branch> https://github.com/jasonlearst/dotfiles.git <dir>`, and runs `chezmoi -S <dir> apply <target>…`; `chezmoi apply <target>…` puts it back.
- **Docs:** `IMPROVEMENTS.md`, ticking an item a task finishes; `README.md`, when installing or bootstrapping changes; a skill's `SKILL.md` under `dot_claude/skills/`, when its script's behaviour changes.

### Working in a chezmoi source

- Source names map to targets: `dot_` becomes `.`, `private_` and `executable_` set modes, `.tmpl` renders with chezmoi data, `modify_` filters the file already there, `symlink_` makes a link, and `.chezmoiscripts/` run on apply. `.chezmoiignore` gates targets by OS, `.isWork` and `.isWSL`. A new root file that isn't a dotfile, like `README.md` or this file, needs an entry there or it lands in `~`.
- chezmoi's default source is the primary checkout, which is back on `main` by the end of every turn: an edit branched in place there switches back once it's committed. In a worktree, pass `-S "$PWD"` to every chezmoi command. `chezmoi -S "$PWD" cat <target>` prints a rendered file; run a script or fish function from that copy rather than applying it. `chezmoi -S "$PWD" add <file>` brings a live file into the branch.
- A task never runs `chezmoi apply`, `update`, `re-add`, `edit` or `init`: they write to the live home dir or the primary checkout. Applying belongs to the owner tier.

### Filing issues

- Note the machine: its OS, and `chezmoi data --format json | jq '{isWork, isWSL}'`.
- Check `IMPROVEMENTS.md`. An idea already there is filed from its entry, which has the context, files and approach.
- Then replace that entry's body with a link to the issue, keeping its heading: `Filed as https://github.com/jasonlearst/dotfiles/issues/<n>.` The primary checkout stays untouched, so make the edit with `bash ~/.claude/skills/worktree/worktree.sh new backlog-links docs/link-backlog-to-issues`, which reuses that worktree until it merges. Commit and push it there, and open its PR unless one is already open.
