---
name: file-issue
description: Turn a rough idea or bug into a well-specified issue that a fresh /task session can work cold. Usage: /file-issue <idea or what you saw>
disable-model-invocation: true
---

If the repo root has its own `.claude/skills/file-issue/SKILL.md`, read it and follow it instead of this file. If not, look for `.claude/skills/file-issue/SKILL.md` in each folder above the repo's primary checkout, the first path `git worktree list` prints, stopping before the home folder, and follow the nearest one the same way: a workspace that holds several repos keeps its copy there.

Capture `$ARGUMENTS` as an issue a future session can work cold, with no access to this conversation. Analyse and specify; the fix belongs to `/task`. When `$ARGUMENTS` describes several unrelated problems, give each its own issue.

Investigate read-only: other sessions share this checkout, so its branch and files stay as they are.

Before step 1, read the `## Tasks` section of the repo's root `CLAUDE.md` and `~/.claude/skills/task/forges.md`, which defines `<base>`. With no Tasks section, stop and offer to draft one as `~/.claude/skills/task/tasks-section.md` describes.

1. **Pin down what happened** (bugs). Which screen or action, what the user expected, what they got, and on which device and version. Put any screenshot into words: the issue can't carry images. If you can't name the screen and the expected behaviour, ask one round of questions. Done when someone else could reproduce it from your description.
2. **Locate.** Find the code as it is on `origin/<base>`, whichever branch the checkout is on: `git fetch origin`, then `git grep -n <pattern> origin/<base>` and `git show origin/<base>:<path>`. Note `path:line` for each part, including any other repo or service involved. Read related issues, open and closed. Done when you can name where the current behaviour comes from.
3. **Analyse.** For a bug, find the cause and its evidence: the code path, read-only API calls, logs the user shares. When a test would settle it, write one in a throwaway worktree (`git worktree add --detach <scratchpad>/probe origin/<base>`), run it, keep it for the issue, then `git worktree remove --force <scratchpad>/probe`. Grade the cause **confirmed** (reproduced, or seen in a response or log) or **suspected** (read from code), and name what would confirm a suspicion. For a feature, check whether the code, or a service it relies on, already does it. Done when the cause is confirmed, or the issue says exactly what's left to check.
4. **Write** the body to a scratchpad file, in these sections:
   - **Problem:** the current behaviour and why it falls short, from the user's point of view. For a bug: steps to reproduce, version and device.
   - **Where it comes from:** for each part, a link to the lines that matter, labelled with their `path:line`, at the commit `git rev-parse origin/<base>` prints, in the form `forges.md` gives. Then say what the code there does, quoting inline the phrase that carries the point, such as an identifier, a flag or a message, rather than whole lines. Link every place the issue names, lists of callers included. For a bug: the graded cause, its evidence, and the probe test. Show the code itself only where it is the evidence for a cause that nothing else shows: the reader can't judge the claim without reading the lines, because the point is in how they combine, and no probe, log or response already proves it. That's rarely more than one place in a bug, and almost never in a feature. Show it under the link, in one of two forms:
     - **Embed**, when it's a few lines of code in this repo, each under about 80 characters: repeat the permalink bare, on a line of its own, and GitHub expands it into those lines.
     - **Fenced block** otherwise: copy the part that matters into a fenced block, cutting the rest with `[...]`.
   - **Proposed behaviour:** concrete, for each surface it touches.
   - **Acceptance criteria:** a checkbox list, each item observable, including tests and doc updates. Tag an item only the owner can check the way the Tasks section's owner tier says.
   - **Open questions:** the decisions only the user can make, each with your proposed answer.
5. **Sanitize** if the repo is public, as `~/.claude/skills/task/public.md` says.
6. **File** each issue with its own command. The title names the problem or the wish in a few words, as the user would say it. Assign it to the owner, so they're notified, unless the Tasks section says `Assign: no`. Add the label and board the Tasks section names, if any.
7. **Report** each URL, a two-line summary, and the open questions.
