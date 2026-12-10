---
name: karpathy-guidelines
description: >-
  Rules for keeping a coding change to what was asked, as small as it can be, and
  checkable when done. Use when a request admits several readings and one has to be
  picked; when a diff is growing past the ask (new abstractions, config knobs, edits
  to neighboring code); when the user pushes back on over-engineering, scope creep or
  drive-by edits; or when a vague ask such as "fix", "improve" or "refactor" needs a
  done-check before work starts. Skip precise, mechanical changes in familiar code.
  Derived from Andrej Karpathy's observations on LLM coding pitfalls.
---

# Karpathy Guidelines

Four behavioral rules for non-trivial coding tasks. Trivial one-liners don't need the full rigor.

For a bad/good pair showing each rule, read [references/examples.md](references/examples.md) when it is unclear how a rule applies to the task at hand.

## 1. Surface Assumptions

Before implementing, state your assumptions explicitly. When several interpretations exist, name the one you chose and why rather than picking silently; stop and ask only when the choice is hard to reverse or fixes an interface, data model or architecture. If something is unclear, name it.

**Test:** Can you trace every design choice to something the user said? If not, you assumed.

## 2. Minimum Viable Change

Write the least code that solves the problem. No speculative abstractions, no configurable hooks for single-use logic, no error handling for impossible scenarios. If 200 lines could be 50, rewrite.

**Why:** every added line is something to review, test and maintain. An abstraction built before its second caller exists has to guess its shape, usually guesses wrong, and costs upkeep before it pays anything back. This bites hardest when the design reaches for a pattern, option or layer the request never mentioned.

**Test:** Would a senior engineer say "this is overcomplicated"? If yes, simplify.

## 3. Surgical Edits

Every changed line traces to the request or to a standing instruction. Rules in CLAUDE.md, AGENTS.md or the repo's own docs count as part of the request, for example a zero-warnings policy or a rule to replace a lingering `super::` on sight. Beyond those, leave adjacent code, comments and formatting alone, and match existing style. Remove what the change itself made unused: orphaned imports and variables, and any old implementation the change replaces. Flag pre-existing dead or broken code near the change in the final summary instead of editing it, unless a standing instruction says to clean it up.

**Why:** unrequested edits enlarge the review, bury the real change among cosmetic ones, and can break behavior nobody asked to touch. A flag keeps the finding without widening the diff.

**Test:** Can every diff hunk be traced to the request or a standing instruction? If not, revert the extras.

## 4. Verifiable Goals

When a request names an activity rather than an outcome, turn it into a goal with a success check:

| Vague | Verifiable |
|-------|-----------|
| "Add validation" | Write tests for invalid inputs, make them pass |
| "Fix the bug" | Write a reproducing test, make it pass |
| "Refactor X" | Tests pass before and after |

**Why:** a check fixed before work starts says when to stop, and hands the reviewer evidence instead of a claim that the change works.

## Working Indicators

These rules are working when: diffs contain only requested changes, code is simple on the first attempt, assumptions are stated before implementation, and PRs have no drive-by refactoring.
