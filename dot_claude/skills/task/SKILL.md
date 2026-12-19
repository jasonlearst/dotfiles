---
name: task
description: Work one or more issues end to end in their worktree — brief, build, verify, open the PR. With no number, it takes the worktree's own issues.
argument-hint: "[issue...]"
disable-model-invocation: true
---

If the repo root has its own `.claude/skills/task/SKILL.md`, read it and follow it instead of this file. If not, look for `.claude/skills/task/SKILL.md` in each folder above the repo's primary checkout, the first path `git worktree list` prints, stopping before the home folder, and follow the nearest one the same way: a workspace that holds several repos keeps its copy there.

Issues typed after `/task`: "$ARGUMENTS". Empty quotes mean none were, and step 1 finds them.

Work the task's issues, one or several, in one branch and one PR. The issues are the brief and the PR is the hand-off; this session's chat is disposable.

Before step 1, read the `## Tasks` section of the repo's root `CLAUDE.md` (forge, setup, checks, owner tier, visibility) and `~/.claude/skills/task/forges.md` (the command for each forge step below). With no Tasks section, stop and offer to draft one as `~/.claude/skills/task/tasks-section.md` describes. In a public repo, `~/.claude/skills/task/public.md` governs every comment, commit message and PR body.

## 1. Worktree and issues

The session must be in a worktree that isn't another task's. The `worktree` command makes it at `.claude/worktrees/task-<issue>`, named for the first of its issues, or reuses one the branch already has elsewhere; Workbench's button makes it beside the repo, on a branch that may not carry an issue number.

Run `worktree issues`. It prints the issues the worktree is for and where it got them: a recorded list, the branch's name or the folder's. It fails in the primary checkout, and when it finds none; if it fails any other way, stop and say so. What it says and what was typed settle the task's issues:

- In the primary checkout, stop, whatever was typed.
- Some typed, and the worktree's issues are all different: it's another task's worktree, so stop.
- Some typed otherwise: the task's issues are exactly those.
- None typed, and it printed some: the task's issues are those. Name each with its title, say where the numbers came from, and go on without asking. Ask first only when the number came from a name and that issue is closed or can't be read: it may be no issue at all, as in `feat/2-factor-login`.
- None typed, and it found none: ask the user which issues to work, and take the answer as if it had been typed.

Where it says stop, tell the user to make the worktree, with `worktree <issue>...` in a terminal tab or `! worktree <issue>...` in the project's main Claude tab, adding `--base <base>` when the Tasks section names a Base, unless the repo's `CLAUDE.md` says how its worktrees are made. Then they open a Claude tab on it, which Workbench lists under the repo's project by its branch, and run `/task` there, with the numbers only if something other than `worktree` made it. A session stays in the folder it started in, so that every tab in Workbench matches the folder it works on. If the only thing that makes this another task's worktree is a number in a name that isn't an issue, say that `! worktree issues <issue>...` here records the right ones, and `/task` then goes on.

Then run `worktree prepare` in the worktree, adding `--base <base>` when the Tasks section names a Base. It fetches origin, fast-forwards a branch with no commits of its own and nothing uncommitted, copies the `.worktreeinclude` files that are missing, and says what it did. Pass that on, including why it left a branch where it is. If it fails, stop and say so.

When `worktree issues` found none, or went by the folder's name, and `prepare` reports commits of its own, a merged branch, uncommitted changes or a detached HEAD, ask the user whether this is the task's worktree before going on.

Last, unless that list is already recorded or HEAD is detached, record the task's issues with `worktree issues <issue>...`, so the next session needs no number. It replaces the earlier list: tell the user about any issue it says the worktree no longer has.

## 2. Brief

Read every issue with its comments, and look for a PR from this branch. If there's one, you're resuming: read it too. A branch made on another machine comes without its recorded list, so compare the task's issues with the PR's closing lines (step 5). When no numbers were typed, an issue that only the PR has joins the task: say so, and record the longer list. When some were typed, ask whether it's still part of the task, since the branch may hold work for it already, and take its line out of the PR if it isn't. A draft whose body has `## <tier> pending` resumes at that tier in step 4. With a local hand-off, so does a comment on any of the issues headed `## <tier> pending` that no later `## <tier>` comment answers.

Restate the goal and acceptance criteria in a few lines, the criteria grouped by issue when there are several. If an issue has open questions that change what you build, ask them before writing code, then post the questions and answers as a comment on that issue so the brief stays whole. If an issue's cause is graded suspected, confirming it comes first.

Decide whether any criterion needs the owner, from the Tasks section's owner tier and any criterion tagged for it, and say so in the restated goal: which device, roughly how many checks, and how long.

Done when every acceptance criterion of every issue is something you can check, and the user knows whether they'll be needed.

## 3. Build

Run the Tasks section's setup for the areas you touch. Read the guides the Tasks section or `CLAUDE.md` names for those areas, then the code. Add or update tests alongside the change; a `fix/` branch adds a test that fails without the fix. Update the docs the Tasks section lists when behaviour changes. With several issues, commit each one's changes separately where the changes are separate. Done when the code meets each acceptance criterion and its tests exist.

## 4. Verify

Run the Tasks section's check tiers in order. A tier starts only when the one before it is green, so the owner is never called in for a build a test could have rejected. For a UI change, look at screenshots of every changed screen, light and dark.

Run the owner tier only when step 2 said so. If the Tasks section names a runbook, follow it. Otherwise:

1. Commit, push, and open a draft PR, with the owner's review requested and assigned as `forges.md` says, whose body has the closing lines (step 5) and lists the checks under `## <tier> pending`, before asking the owner anything: an unanswered question then loses nothing. With a local hand-off, commit and post the checks as a comment headed `## <tier> pending` instead, each on the issue it's for: the issue outlives the session.
2. Send a `PushNotification` if the session has that tool, then ask one blocking `AskUserQuestion` with the whole setup: which device, what to connect or unlock, how many checks, how long, and which installed build gets replaced.
3. Give the checks one at a time, waiting for each result.
4. On a failure, fix it, re-run the tiers below that the fix touches, push, and repeat only the affected checks.
5. Replace `## <tier> pending` with `## <tier>` and the results. With a local hand-off, post them as a new comment headed `## <tier>` on the same issue.

Done when every tier the task needs is green and every acceptance criterion has been observed, not assumed.

## 5. Hand off

The Tasks section's hand-off is a PR unless it says local. With a PR hand-off, running `/task` is the go-ahead to push this branch and open its PR. Merging, force-pushing and releases still wait for the user.

The worktree stays after the hand-off: the user may test it, and review fixes may follow. Say what removes it once the work is merged, with `--base <base>` on `worktree clean` when the Tasks section names a Base:

- `worktree clean`, for a worktree under `.claude/worktrees/`
- Workbench, for one it made, after the PR merges
- `worktree clean` again, for one Workbench made in a repo whose hand-off is local: it asks Workbench to remove it, which works once the merge is pushed

The closing lines are one line per issue: `Closes #<n>` when all its acceptance criteria are observed, `Refs #<n>` otherwise. Each issue needs its own keyword: `Closes #12 #15` closes only #12.

With a local hand-off, commit, then report the branch, what changed, the verification, the follow-ups, the worktree's path and what removes it. No PR will carry the issues, so the last commit's message does: end it with their closing lines, and the push after the merge closes the ones that say `Closes`. One with an owner check pending says `Refs`, and stays open with the `## <tier> pending` comment on it. The branch stays unpushed until the user asks for the merge; skip the steps below.

1. Commit with Conventional Commit subjects and the session's attribution trailers.
2. `git push -u origin HEAD`.
3. Open the PR against the base branch, or update the draft and mark it ready. Either way it ends up with the owner's review requested, which is how they hear about it, and assigned as `forges.md` says. The body has: a summary, the closing lines, what changed per area, verification (commands and results, screens checked, screenshot paths), the owner tier (results, or not needed and why), and anything left for a follow-up issue.
4. If the Tasks section says the repo runs CI, wait for it, and fix and push until it's green.
5. Give the user the PR URL, the follow-ups, the worktree's path, what removes it, and how to try the change from there. Work the issues raised but didn't ask for goes to `/file-issue`, not into this PR.
