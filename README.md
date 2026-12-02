# dotfiles

These are my personal dotfiles.  I use these over multiple platforms and machines.

## Installation

On a Mac where you want the Brewfile's packages, install [Homebrew](https://brew.sh) first: chezmoi doesn't install it, and on Macs without it the apply skips the packages (and the Dock PATH below). Installing Homebrew later makes the next `chezmoi apply` catch up.

The Brewfile also installs App Store apps, so sign in to the App Store before the first apply. Until those installs succeed, every apply runs the Brewfile again.

The below command installs chezmoi and initializes the dotfiles. See: [chezmoi One-line binary install](https://www.chezmoi.io/install/#one-line-binary-install) for more information.

```sh
sh -c "$(curl -fsLS get.chezmoi.io/lb)" -- init --apply https://github.com/jasonlearst/dotfiles.git
```

Uses HTTPS so it works on machines that don't yet have a GitHub SSH key (e.g. a fresh remote server). To push from this machine later, switch the remote to SSH:

```sh
git -C ~/.local/share/chezmoi remote set-url origin git@github.com:jasonlearst/dotfiles.git
```

Run `tmux` and install plugins with `prefix + I` (capital i, as in in Install)
Run `nvim` and install plugins with `:Lazy sync`
Run `vim` and install plugins with `:PlugInstall`

On a personal Mac, `init` also asks for the AI agent's git name and email, and the name of the machine's agent SSH key (it offers the key already in `~/.agent-identity/ssh/`, or the hostname). The apply sets up the agent's identity in `~/.agent-identity` and runs `agent-setup`, which creates the machine's SSH key and lists the credentials still to create in a browser. Run `agent-setup` again until it reports nothing left; `~/.agent-identity/README.md` explains the rest. On a Mac set up before the key-name question existed, run `chezmoi update --init`: until `init` has asked it, chezmoi stops at `~/.agent-identity/activate` with "run chezmoi init".

On a work machine, `init` also asks for your personal git name and email, which git uses for this repo only (it needs git 2.36 or later; older versions ignore the rule without saying so). `~/.ssh/config` isn't managed there, so the work one stays as it is. A machine set up before these questions existed gets them from `chezmoi init`, not from `chezmoi update`.

On a personal Mac with Homebrew, the first apply also asks for your password once, to put Homebrew on the PATH of apps opened from the Dock (git hooks that Workbench or Fork run, like git-lfs's, need it). Restart the Mac afterwards. An apply that can't ask, with no terminal, says so and leaves it to the next apply.

### A machine with dotfiles of its own

The one-line install applies at once, and an apply replaces every file the repo manages, such as `~/.profile` or `~/.tmux.conf`, with the repo's copy. On a machine whose own copies hold anything worth keeping, a server with a distro's `.profile` for one, initialize without applying and look first. The install puts chezmoi in `~/.local/bin`, which may not be on the PATH yet:

```sh
sh -c "$(curl -fsLS get.chezmoi.io/lb)" -- init https://github.com/jasonlearst/dotfiles.git
~/.local/bin/chezmoi diff                      # what an apply would change
~/.local/bin/chezmoi apply --dry-run --verbose
~/.local/bin/chezmoi apply
```

Before applying, move what's worth keeping: into the repo if every machine should have it (`chezmoi merge <file>` opens a three-way merge), or into `~/.profile.local` if it belongs to that machine alone. `~/.profile` reads that file last, and chezmoi leaves it alone.

The same goes for a file newly added to the repo with `chezmoi add`: on every other machine, check `chezmoi diff <file>` before its next `chezmoi update`.

### Personal hosts

The ssh config's personal hosts are encrypted with [age](https://www.chezmoi.io/user-guide/encryption/age/) in `private_dot_ssh/private_config.d/`. A machine without the key skips them and applies cleanly, so servers and work machines never get them. The key is kept in 1Password, as the document `chezmoi age key`. On a machine you sit at, fetch it once and apply:

```sh
mkdir -p ~/.config/chezmoi && op document get "chezmoi age key" --out-file ~/.config/chezmoi/key.txt && chezmoi apply
```

On a machine set up before the hosts were encrypted, run `chezmoi init` first: until it has, chezmoi stops with "encryption not configured".

The key was made once, for the dotfiles alone, with `chezmoi age-keygen -o ~/.config/chezmoi/key.txt`. Its public half is the `recipient` in `.chezmoi.toml.tmpl`. Don't run that where `key.txt` exists: it replaces the key without asking, and what was encrypted to the old one can then only be read with the copy in 1Password. Edit the hosts with `chezmoi edit ~/.ssh/config.d/hosts`.

## Usage

Use the dotfiles!

## Contributing

If you have any ideas for improvement feel free to contribute!

1. Fork it!
2. Create your feature branch: `git checkout -b my-new-feature`
3. Commit your changes: `git commit -am 'Add some feature'`
4. Run `./check`, which renders the dotfiles for each kind of machine and runs the tests. The pull request runs it again on Linux and macOS.
5. Push to the branch: `git push origin my-new-feature`
6. Submit a pull request :D

## Credits

[http://dotfiles.github.io/](http://dotfiles.github.io/)  
[chezmoi Dotfiles Manager](https://www.chezmoi.io/)

## License

MIT — see [LICENSE.txt](./LICENSE.txt).
