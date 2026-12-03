---
name: task
description: Work one issue end to end in its worktree — brief, build, verify, open the PR. Usage: /task <issue>
disable-model-invocation: true
---

If the repo root has its own `.claude/skills/task/SKILL.md`, read it and follow it instead of this file. If not, look for `.claude/skills/task/SKILL.md` in each folder above the repo's primary checkout, the first path `git worktree list` prints, stopping before the home folder, and follow the nearest one the same way: a workspace that holds several repos keeps its copy there.

Work issue `$ARGUMENTS`. The issue is the brief and the PR is the hand-off; this session's chat is disposable.

Before step 1, read the `## Tasks` section of the repo's root `CLAUDE.md` (forge, setup, checks, owner tier, visibility) and `~/.claude/skills/task/forges.md` (the command for each forge step below). With no Tasks section, stop and offer to draft one as `~/.claude/skills/task/tasks-section.md` describes. In a public repo, `~/.claude/skills/task/public.md` governs every comment, commit message and PR body.

## 1. Worktree

The session must be in a worktree that isn't another task's. The `worktree` command makes it at `.claude/worktrees/task-$ARGUMENTS`, or reuses one the branch already has elsewhere; Workbench's button makes it beside the repo, on a branch that may not carry the issue number. Stop here in any of these:

- the primary checkout, the first path `git worktree list` prints
- `.claude/worktrees/task-<m>`, where `<m>` isn't `$ARGUMENTS`
- a branch named for another issue: `git branch --show-current` prints `<type>/<m>-...`, where `<m>` isn't `$ARGUMENTS`

There, tell the user to make the worktree, with `worktree $ARGUMENTS` in a terminal tab or `! worktree $ARGUMENTS` in the project's main Claude tab, adding `--base <base>` when the Tasks section names a Base, unless the repo's `CLAUDE.md` says how its worktrees are made. Then they open a Claude tab on it, which Workbench lists under the repo's project by its branch, and run `/task $ARGUMENTS` there. A session stays in the folder it started in, so that every tab in Workbench matches the folder it works on.

Then run `worktree prepare` in the worktree, adding `--base <base>` when the Tasks section names a Base. It fetches origin, fast-forwards a branch with no commits of its own and nothing uncommitted, copies the `.worktreeinclude` files that are missing, and says what it did. Pass that on, including why it left a branch where it is. If it fails, stop and say so.

When the branch doesn't match `*/$ARGUMENTS-*` and `prepare` reports commits of its own, a merged branch, uncommitted changes or a detached HEAD, ask the user whether this is the task's worktree before going on.

## 2. Brief

Read the issue with its comments, and look for a PR from this branch. If there's one, you're resuming: read it too. A draft whose body has `## <tier> pending` resumes at that tier in step 4. With a local hand-off, so does an issue comment headed `## <tier> pending` that no later `## <tier>` comment answers.

Restate the goal and acceptance criteria in a few lines. If the issue has open questions that change what you build, ask them before writing code, then post the questions and answers as a comment on the issue so the brief stays whole. If its cause is graded suspected, confirming it comes first.

Decide whether any criterion needs the owner, from the Tasks section's owner tier and any criterion tagged for it, and say so in the restated goal: which device, roughly how many checks, and how long.

Done when every acceptance criterion is something you can check, and the user knows whether they'll be needed.

## 3. Build

Run the Tasks section's setup for the areas you touch. Read the guides the Tasks section or `CLAUDE.md` names for those areas, then the code. Add or update tests alongside the change; a `fix/` branch adds a test that fails without the fix. Update the docs the Tasks section lists when behaviour changes. Done when the code meets each acceptance criterion and its tests exist.

## 4. Verify

Run the Tasks section's check tiers in order. A tier starts only when the one before it is green, so the owner is never called in for a build a test could have rejected. For a UI change, look at screenshots of every changed screen, light and dark.

Run the owner tier only when step 2 said so. If the Tasks section names a runbook, follow it. Otherwise:

1. Commit, push, and open a draft PR, with the owner's review requested and assigned as `forges.md` says, whose body lists the checks under `## <tier> pending`, before asking the owner anything: an unanswered question then loses nothing. With a local hand-off, commit and post the checks as a comment on the issue, headed `## <tier> pending`, instead: the issue outlives the session.
2. Send a `PushNotification` if the session has that tool, then ask one blocking `AskUserQuestion` with the whole setup: which device, what to connect or unlock, how many checks, how long, and which installed build gets replaced.
3. Give the checks one at a time, waiting for each result.
4. On a failure, fix it, re-run the tiers below that the fix touches, push, and repeat only the affected checks.
5. Replace `## <tier> pending` with `## <tier>` and the results. With a local hand-off, post them as a new comment headed `## <tier>`.

Done when every tier the task needs is green and every acceptance criterion has been observed, not assumed.

## 5. Hand off

The Tasks section's hand-off is a PR unless it says local. With a PR hand-off, running `/task` is the go-ahead to push this branch and open its PR. Merging, force-pushing and releases still wait for the user.

The worktree stays after the hand-off: the user may test it, and review fixes may follow. Say what removes it once the work is merged, with `--base <base>` on `worktree clean` when the Tasks section names a Base:

- `worktree clean`, for a worktree under `.claude/worktrees/`
- Workbench, for one it made, after the PR merges
- `worktree clean` again, for one Workbench made in a repo whose hand-off is local: it asks Workbench to remove it, which works once the merge is pushed

With a local hand-off, commit, then report the branch, what changed, the verification, the follow-ups, the worktree's path and what removes it. No PR will carry the issue, so the last commit's message does: end it with `Closes #$ARGUMENTS` when every criterion is observed, and the push after the merge closes the issue. End it with `Refs #$ARGUMENTS` while an owner check is pending, and the issue stays open with the `## <tier> pending` comment on it. The branch stays unpushed until the user asks for the merge; skip the steps below.

1. Commit with Conventional Commit subjects and the session's attribution trailers.
2. `git push -u origin HEAD`.
3. Open the PR against the base branch, or update the draft and mark it ready. Either way it ends up with the owner's review requested, which is how they hear about it, and assigned as `forges.md` says. The body has: a summary, `Closes #$ARGUMENTS`, what changed per area, verification (commands and results, screens checked, screenshot paths), the owner tier (results, or not needed and why), and anything left for a follow-up issue.
4. If the Tasks section says the repo runs CI, wait for it, and fix and push until it's green.
5. Give the user the PR URL, the follow-ups, the worktree's path, what removes it, and how to try the change from there. Work the issue raised but didn't ask for goes to `/file-issue`, not into this PR.
