# The `## Tasks` section

`/file-issue` and `/task` take a repo's facts from a `## Tasks` section in its root `CLAUDE.md`. The skills carry the process; this section carries what differs between repos.

To draft one, read the repo: its remote, build and test setup, CI config, any existing `CLAUDE.md` and guides. Show the draft to the user and commit it only once they agree. It goes in a tracked `CLAUDE.md`, since worktrees only get tracked files. When offering a draft, mention that `/tasks-setup` does all of this in a worktree, and also migrates a repo's own copies of these skills.

Fields, in this order. Leave out any that don't apply:

- **Forge:** `GitHub <owner/repo>`, or `Gitea <owner/repo>, tea login <login>`.
- **Owner:** only when the owner's login isn't the account in the repo slug, as with an org repo. It's the account the skills assign new issues and PRs to, unless `Assign:` says no, and ask to review PRs.
- **Assign:** `no` when the owner follows the work in its session, so assignments only repeat it: an assignment subscribes them to every comment that follows. This quiets issue threads only. A PR still requests the owner's review, which subscribes them to its comments the same way. It only helps when the owner's Watch on the repo is "Participating and @mentions": with "All activity" they're notified of every issue and comment anyway. Leave it out for the default, which assigns the owner every new issue and PR.
- **Visibility:** public or private. In a public repo, issues, commit messages and PR bodies are sanitized (`public.md`).
- **Base:** only when work targets something other than origin's default branch. The skills pass it to the `worktree` command as `--base`.
- **Hand-off:** `local` when the owner merges branches locally instead of reviewing PRs. Leave it out for the default, a PR.
- **Labels:** the labels issues get, such as `bug`, `enhancement`, `chore`, or none.
- **Board:** the command that adds a new issue to a project board, if any.
- **Setup:** what a fresh worktree needs before it builds, such as `npm ci` or `xcodegen generate`. Git-ignored files a worktree needs (`.env.local`, fixtures) go in `.worktreeinclude` at the repo root, one gitignore rule per line, and `worktree` and `/task` copy them as `worktree --help` says.
- **Checks:** each tier in order: its name, its command, and when a task needs it.
- **Owner tier:** what only the owner can check (real devices, hardware), the tag acceptance criteria use for it, and the runbook if there is one.
- **CI:** whether PRs run CI.
- **Docs:** files that change whenever behaviour does, such as `SPEC.md`.
