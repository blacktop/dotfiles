---
name: high-tide
description: Self-handoff and durable lesson capture workflow. Use when the user says high tide or is about to run `/clear`, or after a long confusing/debugging session where lessons learned should be preserved for the next fresh session or written to project-local `docs/.ai/lessons/`. A high context meter or a compaction notice alone is not a trigger: the harness compacts long sessions on its own.
---

# High Tide

Use this skill to write a handoff that a fresh session can resume the same work from after `/clear`, and to save the durable project lessons a long or confusing session taught.

## When to Use

- Use when the user invokes `$high-tide`. A high context meter or an auto-compaction notice alone is not a reason to stop: the harness compacts long sessions and the work continues.
- Use before the user runs `/clear` so the next fresh session can resume from a compact handoff instead of the full transcript.
- Use after a long debugging or research session where confusion, false trails, blockers, or hard-won corrections would save future agents real time.
- Use when a project lesson should be saved to the most specific `docs/.ai/lessons/` directory before the current context is discarded.

## When NOT to Use

- Do not interrupt a short, low-context task just to produce process notes.
- Do not create files when the user requested read-only, review-only, report-only, or diagnostic-only work.
- Do not replace a requested final answer with a handoff when the task is already complete.
- Do not claim a context threshold was crossed unless a measured source reports it.
- Do not write project lessons for one-off session trivia, ordinary command failures, or facts already obvious from existing docs.

## Context Usage

The handoff's `context usage` and `context source` fields tell the next session how full this one was. The reading does not decide whether high tide runs or when work stops.

Record a percentage only when a tool or the harness measured it, and name where it came from. Measured sources are Claude status-line JSON (`context_window.used_percentage`), a status line rendered from that field such as `ctx:87%`, per-session telemetry written from the same payload, Claude `/context` output, Codex `/status` or `/statusline` context items, and any harness meter that shows a concrete number. A status-line script's code shows which field it renders, not the current value.

Environment variables are not a source: neither Claude nor Codex exports current usage, and variables such as `CLAUDE_AUTOCOMPACT_PCT_OVERRIDE` configure compaction rather than report it. Counts of tool calls or file reads and elapsed time are estimates. Without a measured source, record `context usage: unknown; measured source unavailable`. If automatic compaction already happened, note in the handoff that earlier detail may have been summarized away.

`scripts/context_percent.py` normalizes these inputs into a used percentage and prints the source to record, converting values reported as remaining context. With no input it reads this session's telemetry at `<config-dir>/statusline/by-session/$CLAUDE_CODE_SESSION_ID.json` and ignores any file it cannot tie to this session, because with several agents running the newest file on disk usually belongs to another pane. It exits `0` with a measured value, `1` when it found none, and `2` when the input holds conflicting percentages or the arguments are invalid.

```bash
scripts/context_percent.py --json                             # this session's telemetry
printf '%s\n' 'ctx:87%' | scripts/context_percent.py --json   # rendered status line
scripts/context_percent.py --mode remaining --json '4%'       # a value known to be remaining
scripts/context_percent.py --self-test                        # after editing the helper
```

## Stop Rule

When the user says high tide or is about to run `/clear`, pause new implementation work until the handoff is written. The handoff records the session at the moment it is written, and after `/clear` the fresh session knows only what the handoff says, so work done in between is lost to it. Read only what keeps the handoff accurate, such as the branch, the current diff and the last test result. Record broad searches and new experiments as the next action or an open question instead of running them now: each one either delays the reset the user is waiting for or finishes after the handoff and goes unrecorded.

When high tide runs to capture lessons after a long session and no reset is planned, nothing pauses. Save the lessons, then continue the task.

Do not use delegation as a loophole for more parent-context work. It is only appropriate when the delegated agent/workflow can operate from a compact prompt and return a compact result, or when its output can be referenced as an artifact path for the next fresh session.

If the current user request was read-only, report-only, review-only, diagnostic-only, or otherwise forbids writes, do not create files; return the handoff in the response. Otherwise, save a durable note if the repo/workspace convention is clear.

Prefer these paths:

- repo-local: `docs/.ai/handoffs/<timestamp>-high-tide-<slug>.md`
- no repo or writes unavailable: return a fenced handoff for the user to paste after `/clear`

Do not edit global or agent-memory files unless the user explicitly asks. Project-local lesson files under `docs/.ai/lessons/` are allowed when they meet the Project Lessons criteria and the current task permits writes.

## Gather

Capture only execution-critical context. Use concrete file paths, commands, artifacts, and dates. Include:

- objective and current task
- measured context usage and source, or `unknown` with why it is unavailable
- branch, worktree, repo, and current directory
- files changed or read that matter
- commands/tests run and exact pass/fail state
- completed work and current state
- remaining work, next smallest action, and stop rules
- constraints from the user or repo instructions
- blockers, assumptions, and open questions
- generated artifacts or reports and where they live

## Lessons Learned

This is the part future agents usually need most. Record the expensive parts of the session:

- confusion: what was misunderstood or unclear
- false trail: what was tried or considered and why it was wrong
- blocker: what actually stopped progress
- correction: the evidence or command that resolved it
- future shortcut: what the next agent should do first or avoid

Keep this operational. Do not include private chain-of-thought; summarize observable misunderstandings, rejected hypotheses, and evidence.

## Project Lessons

Write a separate lesson file when a lesson is durable beyond the current handoff:

- it corrects a recurring misconception about the project
- it records a non-obvious command, fixture, artifact, or oracle future agents should use
- it explains why an approach was rejected and that rejection should not be rediscovered
- it documents a repo-specific workflow trap, ignored-file behavior, nested repo boundary, or test baseline
- it applies to more than the current session's next step

Choose the most specific project root that owns the lesson:

- single-project repo: `<repo>/docs/.ai/lessons/<yyyy-mm-dd>-<slug>.md`
- multi-crate Rust workspace, crate-specific lesson: `<repo>/<crate>/docs/.ai/lessons/<yyyy-mm-dd>-<slug>.md`
- multi-crate Rust workspace, cross-crate/workspace lesson: `<repo>/docs/.ai/lessons/<yyyy-mm-dd>-<slug>.md`
- nested repo or submodule: use that nested repo's `docs/.ai/lessons/`
- no writable workspace or write-forbidden task: include a `Project lesson candidate` section in the handoff instead of creating a file

Prefer the nearest `Cargo.toml` package root for Rust crate-specific lessons. Use the workspace root only when the lesson applies across crates or to workspace-level commands.

Use this lesson format:

```markdown
# [Short Lesson Title]

Date: [YYYY-MM-DD]
Scope: [repo, crate, package, or subsystem path]

## Lesson

[One durable fact future agents should know.]

## Evidence

- [command, file, artifact, error, or source path]

## Future Shortcut

[What to do first next time, or what not to retry.]
```

`docs/.ai/` is gitignored on purpose — local-only scratch space. Write the file when writes are allowed and report the path. Never stage, force-add, or commit it, and never suggest tracking it.

## Build The Handoff

If the `handoff` skill is available, discover it by name, read it, and use its
fresh-context shape for the restart prompt. Preserve the exact current model,
harness, and effort when they are known, unless the user names a different
target. If the exact model is unknown, preserve the model family; if even the
family is unknown, use vendor-neutral tuning. For Codex, use OpenAI/Codex.

Use this fallback format:

```markdown
# High Tide Handoff

## Restart Prompt

You are continuing after `/clear`. Use only this handoff plus the repo files you verify. Do not assume earlier chat context exists.

## Objective

[Single concrete outcome]

## Current State

- context usage:
- context source:
- project lessons saved:
- repo/worktree:
- branch:
- cwd:
- completed:
- changed files:
- important read-only context:

## Lessons Learned / Time Savers

- confusion:
  correction:
  future shortcut:
- false trail:
  why rejected:
  evidence:

## Remaining Work

- next smallest action:
- known blockers:
- open questions:
- stop rules:

## Verification

- commands already run:
- commands to run next:
- expected pass/fail baseline:

## Fresh Session Instructions

1. Re-read this handoff.
2. Verify current repo state before editing.
3. Continue from the next smallest action.
4. Report any mismatch between this handoff and the filesystem before proceeding.
```

## Final Response

When high tide is complete, tell the user:

- whether the handoff was saved to a file or returned inline
- any project lesson files written, or `none`
- the exact path if saved
- the restart action, only when the user plans a fresh session: run `/clear`, then paste or reference the handoff. When no reset is planned, do not recommend `/clear`; the session continues and automatic compaction carries it forward.
- any unfinished verification or uncertainty

For rationale and comparable patterns, read `references/context-patterns.md` only when revising this skill or explaining why this workflow exists.
