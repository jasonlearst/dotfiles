---
name: worktree
description: Make a worktree for an issue, then open a Claude tab on it under the repo's project in Workbench; or list and clean up worktrees. Usage: /worktree <issue> | /worktree <name> <branch> | /worktree list | /worktree clean
disable-model-invocation: true
---

If the repo's `CLAUDE.md` says how its worktrees are made (its own script, a map of several repos), follow that instead of this file.

`~/.claude/skills/worktree/worktree.sh` does the git work; run it from any checkout of the repo. This session stays in the folder it started in: the work happens in a new session that starts inside the worktree, so Workbench's tabs and Claude Code's permissions both match the folder each session works on.

Workbench finds a new worktree on its own and lists it under the repo's project, labelled with its branch. Adding it to Workbench by hand before then makes it a top-level project named after its folder, such as `task-<issue>`, which doesn't say which repo it belongs to.

Read the `## Tasks` section of the repo's root `CLAUDE.md` first. On Gitea, put its tea login in front of every script call as `TEA_LOGIN=<login>`, and use `~/.claude/skills/task/forges.md` for forge commands. When the section names a Base, put `WORKTREE_BASE=origin/<base>` in front of every script call as well, with `<base>` as `forges.md` defines it: `new` branches from it, and `list`, `clean` and `prepare` judge merges by it. With no Tasks section, stop and offer to draft one as `~/.claude/skills/task/tasks-section.md` describes.

## `/worktree <issue>`

1. Read the issue's title, state and labels. If it's closed, ask before going on.
2. Name the branch as the Branching section of `~/.claude/CLAUDE.md` says: `<type>/<issue>-<descriptive-summary>`, with the type picked from the issue's label.
3. Run `bash ~/.claude/skills/worktree/worktree.sh new <issue> <branch>`. It fetches origin, then reuses the issue's worktree wherever it is, or a branch that already exists for the issue, before making a new branch from the base at `.claude/worktrees/task-<issue>`. If the issue's worktree is registered but its folder is missing, it stops and says so. It keeps `.claude/worktrees/` out of `git status`, copies the git-ignored files `.worktreeinclude` matches, and prints the worktree's path last.
4. Report the path, the branch, anything reused or copied, and the next step: within about half a minute the worktree appears in Workbench's sidebar under the repo's project, labelled `<branch>`; open a Claude tab on it there and run `/task <issue>`. On a machine without Workbench, start Claude in the worktree's folder instead.

## `/worktree <name> <branch>`

For work without an issue. Skip steps 1 and 2, and pass the name instead of an issue number: the worktree goes to `.claude/worktrees/<name>`. Step 4's next step is the Claude tab alone, since there's no issue for `/task`.

## Workbench's button

The other way to start a task is Workbench's own button, which makes a branch and a worktree and opens a Claude tab in it, followed by `/task <issue>` in that tab. Workbench neither fetches nor reads `.worktreeinclude`, so `/task` makes up for both by running `worktree.sh prepare` in the worktree. It:

1. fetches origin
2. fast-forwards the branch to the base `new` uses, but only when the branch has no commits of its own and nothing is uncommitted; otherwise it says why it left the branch where it is
3. copies the `.worktreeinclude` files that are missing, as `new` does

It never overwrites a file, and right after `new` it has nothing to do. In a repo whose hand-off is local, Workbench may start from a local default branch with merges that aren't pushed yet; `prepare` leaves such a branch alone and says so.

What the button doesn't do:

- **Name the branch for the issue.** It suggests `feat/` plus the first four words of the description, whatever the issue's label, and `/task` doesn't rename it, since Workbench knows the worktree by its branch.
- **Wait for `/task`.** The description is also the new tab's first prompt, so it has to be something safe for Claude to act on, such as `Wait for /task 12`.
- **Pick up earlier work.** It makes a new branch even when the issue already has one. `/worktree <issue>` reuses it.
- **Put the worktree under `.claude/worktrees/`.** It goes beside the repo, at `<repo>.worktrees/<branch with / turned into ->`, unless Workbench's settings say otherwise. Workbench deletes it after its PR merges, when nothing would be lost. After a local merge, `clean` asks Workbench to remove it.

## `.worktreeinclude`

It follows Claude Code, which reads the same file when it makes a worktree (`claude -w`):

- Its lines are gitignore rules: a bare name matches at any depth, a leading `/` anchors to the repo's root, a trailing `/` takes a folder's files, and `!` excludes.
- Only git-ignored files are copied, never a tracked one, and one by one: a file already in the worktree is kept, and symlinks are skipped, as is a file that would land behind one.
- In a wholly ignored folder, such as `node_modules/`, a bare name matches nothing. A line has to match the folder or lead into it, like `cache/` or `secrets/*.env`. Once one does, every line applies to that folder's files.

## `/worktree list` and `/worktree clean`

`list` shows each worktree with its PR, status, size and verdict. `clean` without `--yes` is a dry run: show the user what it would remove, and run it with `--yes` once they agree, adding `--keep <path>` for each worktree they want spared, with the path as `clean` showed it. It removes a worktree and its branch only when the branch is merged, nothing is uncommitted, and no process has files open inside it. Merged means its PR merged with the same head commit, or its head merged into the base with `--no-ff` after the branch had commits of its own: a branch just made can sit on a merged head, and `clean` keeps it, saying `no commits of its own`.

A worktree Workbench made is removed through Workbench (`bench remove`), which takes its row away too, and only while its agent is idle. Workbench refuses one with unpushed commits, which after a local merge means until the merge is pushed; `clean` passes the refusal on. Every other worktree outside `.claude/worktrees/` is kept. Report what was removed and what was refused.
