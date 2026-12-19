# dotfiles

The chezmoi source for the owner's dotfiles, applied on macOS, Linux and WSL, on personal and work machines. `README.md` covers installing, and the backlog is the repo's Gitea issues. The work happens on Gitea, and `main` on GitHub is its public copy.

## Tasks

The facts `/file-issue` and `/task` need about this repo. The process lives in those skills.

- **Forge:** Gitea `jasonlearst/dotfiles`. GitHub `jasonlearst/dotfiles` is a copy for the machines that can't reach Gitea: nothing is filed, opened or merged there ([GitHub's copy](#githubs-copy)).
- **Assign:** no.
- **Visibility:** private for issues, PRs and their comments, which never leave Gitea, so they aren't sanitized. Public for every tracked file, commit message and branch name, which reach GitHub with the merge, so sanitize those. Git's name and email come from chezmoi data (`.user`, `.email`, prompted by `.chezmoi.toml.tmpl`), and the ssh config's personal hosts are age-encrypted (`README.md`, Personal hosts), so no addresses or host names land in the repo, Gitea's included. Don't name them in a plaintext file or a commit message. `.gitea/public-commits` checks each commit's author, committer and trailer addresses, and looks for Gitea's domain, on each PR and again before `main` goes to GitHub.
- **Labels:** `bug`, `enhancement`, `chore`.
- **CI:** `.gitea/workflows/check.yml` runs `./check` on Linux and macOS for each PR. The `macos` runner is a Mac that runs jobs directly, as a CI user of its own. Never use `macos-ui` here: its jobs run as the owner. After the merge, `.gitea/workflows/publish.yml` runs it again on `main`, and pushes `main` to GitHub only if it passes. On GitHub, `.github/workflows/check.yml` runs `./check` on Linux and macOS for every other branch pushed there, such as one from a work machine.
- **Checks:**
  1. **Fast**, every task, from the worktree root:
     - `./check`, about a minute, most of it `tests/worktree.test.sh`, which runs while the rest is checked. It renders the branch for a personal and a work Mac, Linux on amd64 and arm64, WSL and a work Linux machine, checks the syntax of every script, lints with shellcheck and actionlint, and runs every test, all in throwaway homes. A new test goes in `tests/`, taking the source as its argument, or beside the script it tests, named `*.test.*`; `./check` finds both. It needs chezmoi 2.66 or later, git, jq and fish; without zsh, shellcheck or actionlint it skips what needs them and says so, and CI runs it with all three.
     - `chezmoi -S "$PWD" diff <target>…` for each target the change touches, such as `~/.config/fish/config.fish`, shows what applying the branch would change. `chezmoi diff <target>…` without `-S` shows the same for `main`; compare the two so drift already on this Mac isn't taken for the branch's change.
  2. **Owner**, the owner tier.
- **Owner tier:** anything seen only in a live app or on another machine. Tag those criteria `[owner]` and name the machine. No runbook.
  - On this Mac: the shell prompt, abbreviations and keybindings, tmux, nvim and vim, Ghostty, macOS defaults, and `run_onchange_` scripts (which install packages). The owner applies the branch's targets with `chezmoi -S <worktree> apply <target>…`, then opens a new shell or app. That leaves the home dir ahead of `main` until the merge; `chezmoi apply <target>…` from `main` puts it back if the branch is dropped.
  - On Linux, WSL or a work machine: `./check` renders for each, so only behaviour seen live is left. Those machines read GitHub, where the PR's branch isn't: with the owner's OK, `git push github <branch>`, and delete it there after the merge. The owner clones it there, `git clone -b <branch> https://github.com/jasonlearst/dotfiles.git <dir>`, and runs `chezmoi -S <dir> apply <target>…`; `chezmoi apply <target>…` puts it back.
- **Docs:** `README.md`, when installing or bootstrapping changes; the help text in `dot_local/bin/executable_worktree`, and the skills under `dot_claude/skills/` that call it, when `worktree`'s behaviour changes.

### GitHub's copy

- `origin` is Gitea and `github` is GitHub. `main` changes only through a PR on Gitea. GitHub refuses any push to its `main` but the publish job's, which never forces: if it fails because GitHub's `main` has commits Gitea's doesn't, find out where they came from before anything else.
- A change made on a machine that can't reach Gitea arrives as a branch on GitHub. Bring it over with `git fetch github && git push origin github/<branch>:refs/heads/<branch>`, open its PR on Gitea, and delete GitHub's branch once it's merged.
- Gitea's merge button takes its message from `.gitea/default_merge_message/`, because its own default links to Gitea. Each style that writes a commit has its own template. Don't add a `DEFAULT_TEMPLATE.md` or a `REBASE_TEMPLATE.md`: with either, a plain rebase rewrites the last commit's message.
- Don't squash a PR with Gitea's button. It puts the PR's description, which is private, in the commit message, whatever the template says. Squash the branch before the merge instead.

### Working in a chezmoi source

- Source names map to targets: `dot_` becomes `.`, `private_` and `executable_` set modes, `.tmpl` renders with chezmoi data, `modify_` filters the file already there, `symlink_` makes a link, and `.chezmoiscripts/` run on apply. `.chezmoiignore` gates targets by OS, `.isWork` and `.isWSL`. A new root file that isn't a dotfile, like `README.md` or this file, needs an entry there or it lands in `~`.
- chezmoi's default source is the primary checkout, which is back on `main` by the end of every turn: an edit branched in place there switches back once it's committed. In a worktree, pass `-S "$PWD"` to every chezmoi command. `chezmoi -S "$PWD" cat <target>` prints a rendered file; run a script or fish function from that copy rather than applying it. `chezmoi -S "$PWD" add <file>` brings a live file into the branch.
- A task never runs `chezmoi apply`, `update`, `re-add`, `edit` or `init`: they write to the live home dir or the primary checkout. Applying belongs to the owner tier.

### Filing issues

- Note the machine: its OS, and `chezmoi data --format json | jq '{isWork, isWSL}'`.
