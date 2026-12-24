# Panes: Adapter, Waiting, Approvals

## Backend adapter

Every pane call goes through the adapter, never straight to `herdr` / `hc`:

```bash
CTL=~/.claude/skills/herdr-dev/scripts/herdr-ctl.sh
```

Backend: `HERDR_BACKEND=hc|tui` if set → `hc` when `HC_TERMINAL_ID` is set →
`tui` when `herdr agent list` succeeds → `hc` when `hc ls` succeeds →
otherwise exit 3. Exit 3 or no matching pane → report to the Emperor and stop.
Never fall back to headless `codex exec` / `agy --print` / `gemini -p` /
`opencode run`, or silently do the work solo.

| Verb | Behaviour |
|------|-----------|
| `$CTL backend` | `tui` or `hc` |
| `$CTL list` | one line per agent: `<id>\t<agent>\t<status>\t<cwd>`; names normalized (`antigravity`→`agy`, `claude-code`→`claude`) |
| `$CTL status <id>` | `idle｜working｜blocked｜done｜unknown` (hc `error` → `blocked`) |
| `$CTL prompt <id> "<text>"` | paste + submit, no wait; refused (non-zero) while blocked |
| `$CTL wait <id> <seconds>` | until not working; timeout → exit 124 |
| `$CTL read <id> <lines>` | last N screen lines |
| `$CTL keys <id> <key>…` | `enter`, `esc`, `y`, `down`, `ctrl+c`… |
| `$CTL new <id>` | run `/clear` (fresh context) |
| `$CTL start <agent> <cwd> [--pane <id>] [-- <agent args>]` | start an agent, print its id (tui needs `--pane`, at a shell prompt) |
| `$CTL stop <id>` | hc only: kill the agent and its terminal; tui → exit 2 |

Ids look like `w2:p2` (TUI), `t4` or `machine/t4` (hc); use what `$CTL list`
prints. The installed binaries' `--help` is the truth for flags, not the web
docs. Flag changes are fixed in the adapter and its test only
(`bash scripts/test-herdr-ctl.sh`).

**hc notes**
- While `working`/`blocked`, `read` returns only the visible screen.
- `hc send` wraps the prompt as `<hc from="<main id>">…</hc>`. A worker that
  replies through hc is violating its brief: `esc` it.
- `start` creates a hidden child terminal; the Emperor needs `hc attach <id>` to
  watch it. Prefer `$CTL new` on an existing pane.
- A codex started in a new folder shows "Trust this folder?" (status
  `unknown`): `$CTL read`, `$CTL keys <id> enter`, wait for `idle`. A new or
  changed hook then shows "Hooks need review" (also `unknown`, so
  `wait-result.sh` won't wake on it): never trust hooks on the Emperor's behalf.
  Confirm with `$CTL read` that option 3 is "Continue without trusting",
  `$CTL keys <id> down down enter`, and tell the Emperor which hook needs review.

## Dispatch and wait

Briefs go through files, never CLI text. Submit, then wait in the background:

```bash
$CTL prompt <pane> "Read .herdr-dev/tasks/<slug>/<brief>.md and execute it. Write <output>.md when done."
W=~/.claude/skills/herdr-dev/scripts/wait-result.sh
bash $W <reviewer> .herdr-dev/tasks/<slug>/verdict.md <dispatch_id>
bash $W <worker>   .herdr-dev/tasks/<slug>/report.md  <dispatch_id> \
  --approve <worker_worktree> "podman exec -w <container_worktree_path> <container> "
```

**Only `wait-result.sh`** — never a bare `$CTL wait`, a backend's own wait or
`approve-loop.sh`: they return on the first idle/done flicker, and each early
return costs main a full-context turn. It prints exactly one line:

| Result | Do |
|---|---|
| `RESULT_READY` | read the file, continue |
| `NEEDS_REVIEW: <cmd>` | judge it (below), approve or `esc`, re-run the script |
| `BLOCKED` | `$CTL read <pane> 40`: permission prompt → judge it; requirement question → ask the Emperor; then re-run |
| `SETTLED_NO_RESULT` | `$CTL read`. Quota/rate-limit message → the prompt never ran: do not re-send there, ask the Emperor (switch model/provider or wait), re-dispatch with a new id. Sitting at a dialog → handle it. Otherwise dead job |
| `TIMEOUT` (90 min) | `$CTL read`. Progress → re-run; stalled → dead job |

Every return except `RESULT_READY` counts as an interruption: the script logs
it to the task's `events.tsv` for Phase 5's metrics. Don't edit or delete it.

**Dead job**: salvage on-disk work via git, re-dispatch the same brief with a
new `dispatch_id`.

Status labels are not proof: agy can report `done`/`idle` while still working
or while sitting at a file-write dialog. `$CTL read` before acting on one.
`agent_prompt_stalled` (TUI) also fires when prompting a pane that sits at an
approval dialog; check the screen first.

## Approvals

With `--approve`, `approve-loop.sh` auto-approves only:
- commands starting with the literal container prefix;
- `cd <worktree> && …`, and git `add|commit|diff|status|log|show|rev-parse|merge-base|ls-files`
  (`git -C <worktree>` is treated the same);
- the exact restore `git checkout -- public/`;
- codex's file-edit dialog for paths under the worktree, or this task's `report.md`.

Each `&&` segment must pass on its own. Shell metacharacters
(``; & | ` < > $(``), herdr commands, `rm -rf`, `curl`, `wget`, `--output`
and any other git subcommand always stop. Approvals are logged to
`.herdr-dev/approved-<worktree>.log`. Only codex's dialog format is
recognized; other providers fall through to `NEEDS_REVIEW`. After changing
the allowlist run `bash scripts/test-approve-loop.sh`.

**The prefix is matched literally and only one is accepted**: use the exact
form the worker will type (codex runs a wrapper script as `bash <abs-script>
<worktree> …`) and name that same invocation in the brief's test commands.

By hand: `$CTL keys <pane> <key>`; expect several rounds. For a repeated safe
command family, an "always allow for this prefix" option saves interruptions
(it may cover more than the prefix shown). **Never approve a doomed command**
(e.g. bare `php artisan test` where the project needs `podman exec`): `esc`
and send a corrective prompt.

## Fresh context

On a pane's **first dispatch of a ticket**, `$CTL read <pane> 30` and
`$CTL list`. Later dispatches of the same ticket keep the context.

- **cwd is a removed worktree, or (worker) neither the project root nor this
  ticket's worktree** → do not clear it. hc: `hc get <id>` for its flags,
  `$CTL stop <id>`, `$CTL start <agent> <worktree> -- <same flags>`, record
  the new id. codex's sandbox is bound to its startup cwd, so such a pane
  cannot write the new worktree.
- **Another ticket's conversation, or more than half the context used** →
  `$CTL new <pane>`. Never `$CTL prompt <pane> "/clear"`: hc wraps it as
  text and nothing is cleared.
- Otherwise dispatch directly.

After `$CTL new`, in a separate command, confirm it took effect:
- codex: banner and empty `›`.
- agy: the screen clears a few seconds late and swallows prompts sent
  meanwhile. Wait for the banner and an empty `>` with no menu, dispatch, then
  `$CTL read` to confirm the prompt landed before starting the wait.
- opencode (unverified with `/clear`): menu still open → `$CTL keys <pane>
  enter`; the token counter at the bottom right must be gone.
- Not cleared, or another provider → hc: `$CTL stop <old>` then `$CTL start`
  (`$CTL wait <new> 60`, record the id); TUI: `$CTL start … --pane <id>` on a
  plain shell; or ask the Emperor.

An empty screen does not prove an empty context. If an old role's habits could
matter (e.g. requesting a review via `ask`), override them in the brief.
