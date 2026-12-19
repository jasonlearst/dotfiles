# Defaults

Override per-project with a repo-level `CLAUDE.md`.

## Workflow
- Ideas and bugs become issues with `/file-issue`. The `worktree <issue>...`
  command makes a worktree for one issue, or for several to work together,
  which Workbench lists under the repo's project by its branch. A Claude tab
  opened there runs `/task`, which takes the issues from the worktree and works
  them through to the hand-off.
- A repo's facts for those skills (forge, checks, owner tier, hand-off) are in
  the `## Tasks` section of its `CLAUDE.md`.
- A session stays in the folder it started in, so each Workbench tab matches its
  folder. Reach other worktrees with `git -C` and absolute paths, never `cd` or
  `EnterWorktree`.

## Branching
- Never commit to `main` directly. Every change gets a branch off `main`.
- Use a worktree when the work has to stay checked out while it's in
  progress: issue work (`worktree`, `/task`), a change that spans several
  turns before it's committed, or one to test from the branch before merging.
  Also whenever the folder isn't clean on `main`, since that means someone
  else is working there.
- Otherwise branch in place: `git switch -c <branch>`, commit,
  `git switch main`, all in the same turn. The branch waits to merge when
  asked.
- The user saying "use a worktree" or "do it here" overrides either way.
- Branch: `<type>/<issue>-<descriptive-summary>` for issue work,
  `<type>/<descriptive-summary>` otherwise. With several issues, the first
  gives the number and the type. The summary says what changes, in three to
  six words.
- `<type>` is the commit prefix (`feat`, `fix`, `ui`, `chore`, `docs`, `dist`,
  `perf`, `refactor`). An issue's label picks it: `bug` → `fix`, `enhancement`
  → `feat` (or `ui` / `perf` when more precise), `chore` → `chore`, `docs` or
  `dist`.

## Commits
- Conventional Commits subjects: `feat(scope): …`, `fix(scope): …`. Scope optional.
- Subject ≤ 70 chars. Body explains *why*, not *what*.
- Trailer: `Co-Authored-By: Claude <model> <noreply@anthropic.com>` —
  fill `<model>` with the model running this session (e.g. `Opus 4.7`).
- Don't touch `CHANGELOG.md` per-commit — generated at release.

## Merging
- Merge only when asked, with `git merge --no-ff -m "Merge <branch>"` into
  `main` unless told otherwise.

## Before committing
- Build clean. Run tests if touching tested code. For UI, launch + verify by hand.

## Confirm before
- `git push`, force-push, deleting un-merged branches, `--no-verify`,
  version bumps, tags, releases, notarization, publishing.
- Exception: in a repo whose hand-off is a PR, `/task` pushes its own branch
  and opens its PR without asking.

## Code style
- No comments unless *why* is non-obvious — identifiers carry the *what*.
- No "added for X" / "used by Y" comments.
- No planning / decision / analysis files unless asked.
