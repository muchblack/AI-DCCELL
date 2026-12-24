---
name: herdr-dev
description: "Requirement-driven development: a worker pane builds under red-green TDD, a reviewer pane reviews, and failures loop back to the worker. Triggers on: herdr dev, herdr 開發, 需求開發, 文件開發, 跑需求, 接需求, 照文件開發, spec dev, requirement-driven, 需求驅動開發, 從文件開發, 開發這份需求."
argument-hint: "<issue-id|doc-path|description> [--worker=<agent>] [--reviewer=<agent>] | --resume"
metadata:
  short-description: "Herdr requirement-driven dev: main confirm → worker (default codex) → reviewer (default agy) → fix loop"
---

# Herdr-Dev — Requirement-Driven Development Flow (Herdr)

Turns a **requirement document** into reviewed, working code: main confirms,
a worker pane builds, a reviewer pane reviews.

```
input (issue / doc)
  → [main] sync with remote (diverged → stop)
  → [main] confirm requirement      (question → ask the Emperor)
  → [reviewer] review the brief     (max 2 rounds; main arbitrates)
  → [worker] TDD develop            (RED → minimal GREEN, slice by slice)
  → [main] verify via git, merge, /linus-review   (CRITICAL → fix loop)
  → [reviewer] review               (quality, spec, TDD, security, perf)
  → FIX → worker, regression test first (max 2 rounds)
  → PASS with 🟡 → one tuning round → confirmation review → report
```

| File | Read when |
|---|---|
| `references/flow.md` | always — the step-by-step flow, Phase 0–5 and `--resume` |
| `references/panes.md` | Phase 0 (adapter, waiting, approvals); per-provider quirks |
| `references/review-brief.md` | Phase 3 step 4, writing or reading a verdict |
| `references/task-checks.md` | Phase 1 step 4, picking task-specific checks |

## Usage

```
/herdr-dev <issue-id | requirement-doc-path | inline description> [--worker=<agent>] [--reviewer=<agent>]
/herdr-dev --resume
```

`--worker` / `--reviewer` name the agent as shown by `$CTL list` (`codex`,
`agy`, `opencode`…). Defaults: `codex` / `agy`. They must be different
agents: one CLI cannot both write and review the same change.

## Step 0 — Requirement Gate (always runs first)

1. **Issue id** (e.g. `TWCAMP-4`). The tracker is **lite-linear**; every call
   follows `~/.claude/skills/scripts/lite-linear.md` and takes a
   `workspace_key`. Resolve it before `get_issue` — a wrong one builds
   someone else's requirement and closes an unrelated issue in Phase 5:
   `bash ~/.claude/skills/scripts/linear-ws.sh` in the project; `unknown` →
   ask the Emperor and append it to `~/.config/linear-workspaces.tsv`.
   `get_issue` must return the same `workspace_key`; `NOT_FOUND` → stop and
   ask. Record `linear_workspace` in state and use it for the whole flow.
2. **Doc path** → verify it is readable, proceed.
3. **Neither** → AskUserQuestion (四段式) whether an issue or a local document
   exists. If not: PAUSE, tell the Emperor to run `/grill-with-docs` (+
   `/to-spec`), then re-enter with `/herdr-dev <issue-id>`. END TURN.

Never substitute an inline chat description for a missing requirement.

## Roles

| Role | Who |
|---|---|
| Orchestrator | `main`, this session: brief, arbitration, verification, merges, reporting |
| Worker | writes code in its own worktree, on branch `herdr/dev-<slug>` |
| Reviewer | reads and runs tests in a detached worktree; writes only its verdict |

A missing pane → tell the Emperor which agent to start, END TURN; do not spawn
panes unless asked.

## Core Principles

**Requirement**
- main confirms first; never dispatch an ambiguous requirement.
- Scope, behaviour or acceptance ambiguity → AskUserQuestion, at any time.
  Implementation details are the worker's; do not escalate them.
- The brief is reviewed before TDD. The reviewer advises, main arbitrates,
  the Emperor decides scope.

**Evidence**
- TDD is mandatory: no RED and GREEN command evidence → incomplete,
  re-dispatch. Only main may grant an exception (non-behavioural work), with
  the reason recorded before dispatch.
- Trust git, not narration. A report is a claim; `scripts/verify-branch.sh`
  and an independent test run are the check.
- Every dispatch has a new `dispatch_id`; an output file counts only if its
  first line matches the latest one. Timestamps and titles are not evidence.
- Verdicts are structured, bound to the reviewed sha, and cover the whole
  task. A malformed or self-contradicting verdict is corrected, not
  interpreted.

**Boundaries**
- Only main creates, switches or removes worktrees, and only before
  dispatching. Panes verify cwd/branch/base and report a mismatch as a blocker.
- `owns` is a hard gate: any other changed path blocks the merge.
- Every brief forbids herdr commands and delegation. Never approve a
  `herdr`/`hc`/`herdr-ctl.sh` command from a pane: `esc`, then correct it.
- Merge only a clean worktree.

**Review and fixes**
- Every development is reviewed. main runs `/linus-review` first; a CRITICAL
  goes back to the worker without reaching the reviewer.
- Fixes go back to the worker, never re-implemented in main. Max 2 fix
  rounds (including those from `/linus-review` and the boundary gate), then
  escalate to the Emperor.
- 🟡 suggestions get exactly one tuning round, outside the fix cap.

**Finish**
- Record each finished or escalated task with `scripts/record-metrics.py`.
- On PASS with an issue id: comment, move to Done, remove worktrees and the
  dev branch without asking, then recommend the next ticket (read-only).
- One ticket per session.

State lives in `.herdr-dev/state.json`, so background waits survive turns.
Per-task files live in `.herdr-dev/tasks/<slug>/`; a failed `rm` of old ones
is not a blocker.

Notepad (`.herdr/notepad.md`; what to record is in the global CLAUDE.md): a
new task clears it, main appends during work, Phase 5 step 6 distils and
archives it. After a compaction, re-read state.json and the notepad.
