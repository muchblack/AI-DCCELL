---
name: ask
description: Send a request to another agent for collaboration via herdr in a herdr-architecture project.
metadata:
  short-description: Ask agent
---

Use this when the user asks you to delegate to another agent for
collaboration via herdr in a herdr-architecture project.

## Transport Detection (run first)

```bash
CTL=~/.claude/skills/herdr-dev/scripts/herdr-ctl.sh
$CTL backend
$CTL list
```

- Run `$CTL backend`; exit 3 → report to the user and stop.
- `$CTL list` returns tab-separated `<id>`, `<agent>`, `<status>`, `<cwd>`.
  An entry whose `cwd` matches this project's root and whose `agent`
  matches the requested target name (e.g. `codex`, `agy`, `opencode`) →
  use "Herdr Transport" below.
- No matching pane → report to the user and stop. Never fall back to
  headless `codex exec` / `agy --print` / `gemini -p` / `opencode run`,
  or silently do the work solo.

## Herdr Transport

Find panes with `$CTL list`, send with `$CTL prompt`, read with `$CTL read`,
and wait with `wait-result.sh`, run once via `run_in_background: true`.

```bash
# 1. Resolve the pane: pane_id where cwd == this project's root and
#    agent == the requested target name (codex / agy / opencode / ...)
$CTL list

# 2. Long messages go through a scratch file, not inline args — shell-quoting
#    a multi-paragraph brief into a CLI argument is asking for corruption.
#    Write $MESSAGE to a scratch file first. Put a unique
#    dispatch_id: <dispatch_id> on its first line and require the reply
#    file's first line to match it exactly.

# 3. Submit, then run the waiter once via Bash run_in_background:true.
$CTL prompt <pane_id> "Read <scratch-file> and respond. Write your findings to <reply-file> when done."
~/.claude/skills/herdr-dev/scripts/wait-result.sh <pane_id> <reply-file> <dispatch_id>
```

When the wait settles: `$CTL status <pane_id>` for the state, then either
`$CTL read <pane_id> 60` or read
`<reply-file>` if the prompt asked the target to write one. `blocked` means
either an approval prompt (`$CTL keys <pane_id> <key>`) or a real
question for the user — read the pane to tell which. If this call behaves
unexpectedly, the `herdr-dev` skill's "Herdr Dispatch Pattern" section has
the full state-machine detail (stalls, repeated approval cycles, stale-pane
context) — this section only covers the common path for a one-off ask.

## Guardrails

- Need delegation? If no, answer directly.
- After submitting, end the turn; do not poll. The backgrounded call
  re-enters this session when it settles.
- A pane status of `idle`/`done` is not proof of completion: `$CTL read`
  the screen first (some providers report idle at an approval dialog).
- Never approve a command that will fail for environment reasons; `esc` and
  send a corrective prompt instead.
