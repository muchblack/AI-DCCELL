# Herdr-Dev Execution Flow

Inter-AI briefs are in **English**; user-facing output is **Traditional
Chinese**. `$CTL`, waiting, approvals and context clearing:
`references/panes.md`. "Dispatch + wait" below always means that pattern, then
one short line to the user (`<agent> 開發中…` / `審查中…`) and **END TURN**; the
background wait re-enters the session exactly once.

`$ARGUMENTS`: an issue id, a doc path, an inline description (still gated by
Step 0), or `--resume`; optional `--worker=` / `--reviewer=`.

## Step 0: Requirement Gate

See SKILL.md.

---

## Phase 0: Resolve Panes

1. `--resume` → **Resume Handling**.
2. Resolve agent names (default `codex` / `agy`). Same agent twice → ask for
   two different ones, END TURN.
3. `$CTL list` → record worker and reviewer ids, agent names and
   `$CTL backend` in state. Missing pane → say which agent CLI to start, END TURN.
4. `git rev-parse --is-inside-work-tree` → `git_repo` in state.
   - `true` → each pane gets its own worktree, so git indexes never race.
     `.herdr-dev/` must be gitignored.
   - `false` → all panes share the project directory, one writer at a time;
     skip every worktree step. A transient `Unable to write index` → retry once.

---

## Phase 1: main — Confirm the Requirement

1. **Read the requirement** fully. Large → scope to what the user asked; if
   unstated, take the smallest coherent unit and state the assumption.
2. **Sync with the remote before analyzing**: a brief written on a stale main
   re-implements or reverts work pushed from another machine. With `git_repo`
   and a remote:
   ```bash
   git fetch --prune
   UP=$(git rev-parse --abbrev-ref main@{upstream} 2>/dev/null)  # empty → no upstream, skip
   git rev-list --left-right --count main..."$UP"                # "<ahead> <behind>"
   ```
   - behind 0 → continue.
   - only behind → `git merge --ff-only "$UP"` (main checked out, clean tree)
     or `git fetch . "$UP":main`; note relevant pulled commits in the brief.
   - diverged, dirty tree blocking the fast-forward, or fetch failed → show the
     counts or raw error, END TURN.

   Then analyze stack, existing patterns and key files.
3. **Task touches the DB** → `/db` to confirm the schema.
4. **Write the Requirement Brief**:
   - **Goal** — one or two sentences. **Scope** — in / out, explicit.
   - **Affected layers/files** — best effort.
   - **`owns`** — git globs the worker may change, tests included; optional
     **`may_touch_with_reason`**. Lockfiles, route registries and migrations
     are out of bounds unless listed.
   - **Constraints** — versions, environment (container wrapper for PHP, host
     npm), branch `herdr/dev-<slug>`, security-sensitive paths.
   - **Acceptance criteria** — concrete, checkable.
   - **Test seams** — public boundaries; prefer existing ones and the highest
     practical integration level.
   - **Test commands** — smallest per slice + full suite, in the exact form
     the worker will type.
   - **Task-specific checks** — only the matching sections of
     `references/task-checks.md`. They add no scope or ownership.
   - **TDD exception** — normally none; else the reason.
   - **Known pitfalls** — matching lines, verbatim, from the project's
     `.herdr/lessons.md` (by layer, file, command) and
     `~/.claude/herdr-lessons/lessons.md` (by stack tag; first
     `git -C ~/.claude/herdr-lessons pull --ff-only -q`; directory missing →
     run the idempotent `bash ~/agentSkill/bootstrap.sh`), plus
     `bash ~/.claude/skills/scripts/mem-recall.sh --search <ticket keywords>`.
     Project line first on duplicates; none → `none`. Any failure → continue.
     They add no scope or ownership.
   - **Assumptions / Open questions.**
5. **Brief review by the reviewer pane, before any TDD.**
   - **Jev pre-signal** (advisory, first round only): the
     `/linus-analyze` Step 1.2 request (JSON in its `references/flow.md`) with
     `state.requirement` = Goal + Scope + Acceptance criteria, via
     `bash ~/.claude/skills/scripts/jev.sh <request.json>`, request file in the
     scratchpad. **De-identify first**: strip project/product/company names,
     ticket ids, file, class and function names, line refs, user paths,
     hostnames and credentials, then grep for leftovers. Secrets or customer
     data in the brief, a non-zero exit or permission denied → skip silently.
     Flagged (`noul < 0.5` or `abs(noul - 0.5) < 0.3`) → re-read that part:
     tighten the brief, or name the spot in `brief-review.md`. Never cite Jev
     to the user or reviewer, never let it replace the round.
   - `mkdir -p .herdr-dev/tasks/<slug>`; save the brief there as
     `requirement.md`; record
     `brief_sha256`.
   - Issue source: write identifier, title, description and comments
     **verbatim** to `source-issue.md` there. Panes have no lite-linear access.
   - Write `brief-review.md`: `dispatch_id`, the no-herdr line, **read-only
     except the verdict file**, the source path, the project root and
     `requirement.md`. Check that:
     - every source requirement is in scope or explicitly out; nothing added;
     - every criterion is observable and testable at a named seam;
     - test commands exist and fit the execution environment (restate it);
     - `owns` covers what must change and nothing it shouldn't;
     - no conflict with `CONTEXT.md` terms or `docs/adr/`;
     - no edge case implied by the source is missing.
   - Output `brief-verdict.md`: the shape in `references/review-brief.md` with
     `brief_sha256` for `reviewed_sha` and `verdict: APPROVED | REVISE |
     BLOCKED`, same evidence tags. Dispatch + wait; accept only if
     `dispatch_id` and `brief_sha256` match.
   - **main arbitrates each finding**: accept (edit), reject (one-line
     reason), or, if it changes what gets built, ask in step 6. Record in
     `brief_findings`.
   - **Re-review only if** the brief changed beyond wording (scope, criteria,
     test commands, `owns`, `may_touch_with_reason`, constraints) since the last reviewed sha **and**
     fewer than 2 rounds were used; send the dispositions along so rejected
     points aren't relitigated. Otherwise go on. Never re-send an unchanged
     brief, never relabel REVISE as APPROVED. BLOCKED → fix the cause,
     re-dispatch; not a round. This cap is separate from the fix cap.
6. **Questions that change what gets built** (main's or from step 5) →
   AskUserQuestion (四段式), one decision each, cap or not.
7. **Present the brief** (繁中) with its review status — `approved`,
   `reviewed, findings rejected` (reasons), or `changed after last review`
   (what changed) — and proceed without a separate approval round-trip.

State: `{ "step": "brief_review_dispatched", "brief_sha256": "<sha>", "brief_review_round": <n>, "dispatch_seq": <k>, "dispatch_id": "<slug>-<k>", "jev_preflight": {"is_spec_actionable": <p>, "has_unambiguous_acceptance_criteria": <p>} | "skipped", "brief_findings": [{"id": "F1", "disposition": "accepted|rejected|asked", "reason": "..."}] }`
→ `{ "step": "requirement_confirmed", "worker_agent": "codex", "worker": "w1:p2", "reviewer_agent": "agy", "reviewer": "w1:p3" }`

---

## Phase 2: Dispatch Development → worker pane

0. **Worktree** (`git_repo`), from the project root:
   ```bash
   BASE_SHA=$(git rev-parse main)   # first dispatch only; afterwards use state's base_sha
   bash ~/.claude/skills/herdr-dev/scripts/prepare-worktree.sh worker <slug> "$BASE_SHA"
   ```
   It creates or reuses the worktree and branch, copies gitignored `vendor/`,
   `public/build/` and `.env`, and prints the path. Record `worker_worktree`
   and `base_sha` (never changes afterwards). An error → report it, don't
   work around it. Then:
   - Write `owns` to `.herdr-dev/tasks/<slug>/owns.txt`: one git glob per line
     (`app/Foo/**`; `*` does not cross `/`), `?` in front for
     `may_touch_with_reason`.
   - Tests run in a container → confirm its mount covers the worktree; if
     not, flag it to the user, don't guess a fix.
   - PHP: inside the container, `php -r 'require "vendor/autoload.php"; echo (new ReflectionClass(<any app class>::class))->getFileName();'`
     must print a path under the worktree.
   - Needs `node_modules` → install or copy it before dispatch; the worker's
     sandbox may have no network.
1. **Dev brief** → `.herdr-dev/tasks/<slug>/brief.md`: the Requirement Brief +
   the contract below. Write it with a quoted heredoc (`<<'EOF'`), fill values
   by `sed`, then `grep` for empty fields.

   **Every brief** (brief-review, dev, fix, tuning, review) starts with:
   - `dispatch_id: <slug>-<dispatch_seq>`: increment `dispatch_seq` in state for every
     dispatch, even an unchanged re-dispatch; it never resets. The output file
     must start with that exact line.
   - Verbatim: "You are the worker (or reviewer) — do the work yourself. Do
     NOT run any `herdr`, `hc` or `herdr-ctl.sh` command (not even to report
     back — write the result file instead), do NOT spawn, open or prompt other
     agents/panes/terminals/workspaces, and do NOT use `ask`."
   - `git_repo`: the pane may start in the main checkout and must
     `cd <worktree>` first (expected, not a switch); then verify `pwd`, `git
     status`, `git log -1` and stop with a blocker on mismatch. Never
     `git worktree add/switch`, never `cd` back or re-clone. (Brief review has
     no worktree: it reads the main checkout.)

   **Dev, fix and tuning briefs** add, verbatim:
   - "Create and edit files with your built-in file-editing tool (e.g.
     apply_patch). Do NOT write files through shell heredocs (`cat > file
     <<'EOF'`), `python3 - <<'PY'`, `sed -i` or similar, and do NOT chain a
     file write with a test command in one shell call — edit first, then run
     the test command on its own."
   - "Run test/build commands plainly — no `| tee`, no `;`/`&&` chains."
   - "For `git commit`, use a plain one-line `-m \"<message>\"` — no `$(cat
     <<'EOF' …)` or other command substitution in the message."
   - "In a git worktree, request escalated permissions for `git add` and `git
     commit` right away: the sandbox keeps the main repo's `.git/worktrees/`
     read-only, so they fail inside it. Don't try them in the sandbox first,
     and don't report BLOCKED for this."

   (Anything else can't be parsed by approve-loop and wakes main each time.)

   **Worker contract**:
   - Branch `herdr/dev-<slug>`; `git merge-base HEAD <base_sha>` must equal
     the stated `base_sha`.
   - The repo is readable; only `owns` is writable. `may_touch_with_reason`
     needs a one-line reason in the report. Anything else → stop, `BLOCKED`.
     Widening `owns` is a brief change (Phase 1 step 5's re-review rule).
   - Vertical slices, one at a time, public behaviour only. **RED**: test
     first, run it, see it fail for the missing behaviour, not a setup error.
     **GREEN**: just enough code, same command. Full suite after the last one.
   - No test can express the behaviour and no exception was granted → blocker,
     before touching production code.
   - **Stop at acceptance**: criteria covered and suite green → commit, write
     the report. No extra cleanup or refactor; list it under `follow-ups`.
   - **Report** → `.herdr-dev/tasks/<slug>/report.md`, a receipt, not a story:
     `dispatch_id` (line 1), `status` (`DONE`|`BLOCKED`), `attempt`,
     `result_sha` (HEAD after the last commit), TDD table (per slice: RED
     command + expected failure, GREEN command + result), final suite, changed
     files, branch, boundary expansion (`none` or per-file reason), weakened
     checks (`none`, or a reason per deleted/skipped test, muted or changed linter),
     `follow-ups`, `pitfalls` (`none`, or `<trigger> — <pitfall> → <fix>` for a
     trap that cost a retry and could recur; don't write lessons files).
     Quote the test summary line and first failure only (≤20 lines).
   - **Blocker format**, also for any question to main: **goal** (criterion or
     slice), **symptom** (exact command, raw output, ~20 lines), **tried**
     (each attempt and result), **hypothesis** (optional, labelled a guess),
     **ask** (one decision with options, or the missing fact).
2. **Fresh context and cwd check**: `references/panes.md`.
3. **Issue source, first dev dispatch only: mark it started.** `get_issue` for
   `status` and `version`: `backlog`, `todo` or `paused` → `save_issue` with
   `workspace_key: state.linear_workspace`, `id`, `version`,
   `status: "in_progress"` (`VERSION_CONFLICT` → re-read, retry once); already
   `in_progress` → skip; `done` or `canceled` → ask the user before
   dispatching. The call fails → say so in one line and go on.
4. **Dispatch + wait** on `report.md`, with `--approve`.

State: `{ "step": "dev_dispatched", "round": 0, "base_sha": "<sha>", "owns": [...], "dispatch_seq": <k>, "dispatch_id": "<slug>-<k>" }`

---

## Phase 3: Verify → Merge → Self-Review → Dispatch Review

1. **Verify against git, not the report**, from main's checkout on main:
   ```bash
   bash ~/.claude/skills/herdr-dev/scripts/verify-branch.sh <slug> <base_sha> <dispatch_id>
   ```
   | FAIL / CHECK | Do |
   |---|---|
   | `dispatch_id` | not this round's report: `$CTL read`; working → re-wait, settled → dead job |
   | no commits ahead | work exists but is uncommitted → short prompt to `git add` exactly the claimed files and commit; never commit for the worker. No work at all → dead job |
   | `result_sha`, `base_sha` | branch differs from the report → re-check before trusting it |
   | boundary FAIL | don't merge or review: fix brief to revert those paths (no RED needed); counts as a fix round |
   | boundary CHECK | the report must justify each path, else as FAIL |
   | weakened checks CHECK | deleted/skipped test, muted or reconfigured linter: the requirement or the report must justify each, else don't merge; fix brief to restore it, counts as a fix round |
   | worktree not clean | claimed file → worker commits it; stray → confirm deletion with the user. Never `git add -A` |

   (Non-git fallback: check by hand that the shared tree holds nothing beyond
   the claimed changes.) Then:
   - `git log herdr/dev-<slug> --oneline --stat`, spot-check 2–3 key changes.
   - Unless a TDD exception was recorded: changed behavioural tests, credible
     RED, GREEN on the same command. **Run the targeted and full-suite commands
     independently.** Missing or invalid evidence → don't merge, re-dispatch.
   - Requirement-level blocker in the report → AskUserQuestion built from its
     goal/symptom/ask fields; fields missing → have the worker complete them.

   Per Model Tiering, hand the script and test re-runs to a Sonnet subagent
   unless the change is ≲ 30 lines. main decides the merge.
2. **Merge before review**: from main's checkout, `git merge --no-ff
   herdr/dev-<slug>`; record `merge_commit`.
3. **`/linus-review`** on `git diff <parent-of-merge>..<merge-commit>`, inline:
   - CRITICAL → handle as a Phase 4 FIX, reviewer not involved; it consumes a
     fix round. The branch sits behind the merge commit; no rebase needed.
   - Otherwise keep the score and notes for the review brief.
4. **Review brief** → `.herdr-dev/tasks/<slug>/review-brief.md`, per
   `references/review-brief.md`.
5. **Reviewer worktree** (`git_repo`), every round:
   `bash ~/.claude/skills/herdr-dev/scripts/prepare-worktree.sh reviewer <slug> <merge-commit>`
   → record `reviewer_worktree`; same container checks as Phase 2 step 0. "Not
   clean" → look at it, it should hold nothing worth keeping.
6. State the reviewer's working directory in the brief.
7. Fresh-context check, then **dispatch + wait** on `verdict.md`, no `--approve`.

State: `{ "step": "review_dispatched", "round": <n>, "merge_commit": "<sha>", "dispatch_seq": <k>, "dispatch_id": "<slug>-<k>" }`

---

## Phase 4: Handle the Verdict

Accept `verdict.md` only under the rules at the end of
`references/review-brief.md`; otherwise re-wait or correct.

- **PASS, no 🟡** → Phase 5.
- **PASS with 🟡**, tuning not yet done → **Phase 4.5**, before any reporting.
- **BLOCKED** → fix the cause (or ask the user), re-dispatch the same review
  with a new id. Neither PASS nor a fix round.
- **FIX** → back to the worker:
  1. Fix brief → `brief.md`: findings verbatim, ranked; unmet criteria; a
     regression test reproducing each behavioural finding (**RED**) before the
     fix (**GREEN**); same branch, report format and mandatory lines. **Round
     2 adds "already tried"**: round-1 fix commits and why they were rejected.
  2. Dispatch + wait (Phase 2 step 4).
  3. On the reply → **Phase 3 step 1**.
  - After **2 fix rounds** still failing → AskUserQuestion: sticking point +
    options (accept with debt / change approach / change scope), and run Phase
    5's metrics command with `ESCALATED` (a later PASS replaces that row).
  - Requirement disagreement → the user's call, no ping-pong.

State: `{ "step": "fix_dispatched", "round": <n>, "dispatch_seq": <k>, "dispatch_id": "<slug>-<k>" }`

---

## Phase 4.5: Tuning Round (🟡 suggestions)

At most once per task (`tuning_round: 1`); outside the fix cap.

1. **Triage**, default **adopt**. Skip only what (a) contradicts the
   requirement or a user decision, (b) is process feedback that can't be
   applied retroactively (carry it to the next brief), or (c) is
   `needs_validation` on a fact outside the repo. Each skip gets a one-line
   reason. Changes what gets built → AskUserQuestion first.
2. **Tuning brief** → `brief.md`: mandatory lines, same worktree, branch,
   base and `owns`, "do not merge — main merges", adopted suggestions
   verbatim. Behaviour change → RED then GREEN; pure refactor → name the
   guarding tests, suite stays green. `attempt: <n+1>`, labelled "tuning".
3. Dispatch + wait.
4. On the reply → Phase 3 steps 1–3. A CRITICAL is a normal fix round.
5. **Confirmation review** (Phase 3 step 5 worktree at the new merge), scoped
   to `<previous merge>..<new merge>`: each adopted 🟡 resolved, no regression
   on any axis. Same environment constraints and verdict format.
6. PASS → Phase 5; new 🟡 are recorded as debt. FIX → Phase 4, **counts**
   toward the cap.

State: `{ "step": "tuning_dispatched", "tuning_round": 1, "dispatch_seq": <k>, "dispatch_id": "<slug>-<k>", "tuning_adopted": [...], "tuning_skipped": [{"item": "...", "reason": "..."}] }`
→ `{ "step": "tuning_review_dispatched", "merge_commit": "<sha>", "dispatch_seq": <k+1>, "dispatch_id": "<slug>-<k+1>" }`

---

## Phase 5: Report

1. **Summarize** (繁中): what was built, RED/GREEN and final tests, review
   outcome, rounds, branch, skipped 🟡, deferred items / `ponytail:` debt.
2. Merges already happened. Extra commit/push only when asked; commit messages
   in Traditional Chinese with the current model's `Co-Authored-By:` trailer.
   **Record metrics** first (before step 4 removes the branch), from the
   project root:
   `python3 ~/.claude/skills/herdr-dev/scripts/record-metrics.py <slug> PASS [--ticket <id>]`.
   It prints one summary line: include it here and in step 3's comment. If it
   says a review of the numbers is due, tell the user. It fails → say so, go on.
3. **Issue id and final PASS** → report back, with
   `workspace_key: state.linear_workspace` (otherwise skip silently; an
   escalated flow has nothing to report):
   - `save_comment` (繁中): outcome, merge and worker shas, branch, rounds,
     test summary, the metrics line; tuning sha, 🟡 adopted / skipped with reasons, new debt. Not
     idempotent: on an uncertain result check `get_issue` before resending.
   - `get_issue` for `version`, then `save_issue` with `id`, `version`,
     `status: "done"`. `VERSION_CONFLICT` → re-read, retry once.
4. **Clean up** (`git_repo`) once the issue is Done (no issue → final PASS);
   standing order, don't ask. Still `in_progress`, or escalated → keep all.
   - `git status --short` in each worktree; uncommitted changes → stop and
     report, never `--force`.
   - `git worktree remove` worker and reviewer, `git worktree prune`; delete
     scratch dirs this flow created under `.herdr-dev/`.
   - Panes whose cwd was in a removed worktree: hc → `$CTL stop <id>`, drop it
     from state; TUI → tell the user which to restart. Never stop a pane at
     the project root or in another project.
   - `git branch -d herdr/dev-<slug>`; refused → stop and report, never `-D`.
     Ever pushed → report it, don't delete the remote branch.
5. State `{ "step": "done" }`; clean up `.herdr-dev/*.md` working files.
6. **Distil lessons, then archive the notepad.** Sources: `.herdr/notepad.md`
   pitfalls, `pitfalls` of accepted reports, confirmed fix-round findings. Keep
   only what would recur on another ticket; nothing → write nothing.
   - **A tool, framework or command** → `~/.claude/herdr-lessons/lessons.md`,
     under `## <stack>`:
     `- [YYYY-MM-DD] [<stack tags>] <trigger> — <pitfall> → <fix>`.
     - **De-identify**: no project, company, client or product names, ticket
       ids, hostnames, URLs, credentials, customer data or project paths;
       domain names become generic. Makes no sense then → project lesson.
     - Same pitfall listed → bump `×N` on that line instead of adding one.
     - Cap 60 lines. Over it: first merge lines with the same trigger; still
       over → move the oldest unmarked line to `踩坑/<stack>.md` under
       `${OBSIDIAN_VAULT:-/mnt/d/obsidian}/myWiki/20-領域/AI協作記憶` (invalid
       vault → `/mnt/d/obsidian`) through `/mem`: show the line, get consent,
       write, verify and make its path-limited vault commit, then remove the
       original. Never push the vault. Any step fails or consent is pending →
       keep the line above the cap and say so. Content must never be lost.
     - Commit on its `lessons` branch (`git -C ~/.claude/herdr-lessons commit
       -qam "lessons：<一行摘要>"`), show the added lines; push (`git pull
       --rebase -q && git push -q` there) only after the user confirms. The
       file merges with `union`: after a pull, check for the same line twice.
       Directory missing → write nothing, tell the user.
   - **This project's code or domain** → `.herdr/lessons.md`:
     `- [YYYY-MM-DD <slug>] <trigger: layer/file/command> — <pitfall> → <fix>`.
     Drop replaced or dead lines. Cap 30, drop the oldest.
   - **The herdr-dev flow itself** → propose a skill edit to the user.

   Say in one line what was added where, then move the notepad to
   `.herdr/history/<slug>.md`.
7. **Recommend the next ticket** (only when step 3 closed an issue; read-only).
   `list_issues` for the same `project_key`, one call per open status
   (`backlog`, `todo`, `in_progress`; follow `next_cursor`); `get_issue` only
   for candidates that need ranking. Present briefly (繁中):
   - **Ready now** — all blockers Done. Rank: just unblocked, then priority,
     then the parent spec's order.
   - **Still blocked** — one line each with the open blocker.
   - **Debt worth folding in** — `docs/tech-debt.md` items or this ticket's 🟡
     debt naming a ready ticket.
   - **Recommendation** — one ticket, one-sentence reason, and the command
     `/herdr-dev <id>` with this run's non-default `--worker`/`--reviewer`.

   None left → say so. Call fails → say so in one line and skip.
8. **One ticket per session**: recommend a fresh session for the next one
   (`/handoff` if anything is mid-air). Every turn re-reads the whole
   conversation.

---

## Resume Handling (`--resume`)

1. Read `.herdr-dev/state.json`. Absent → "No active /herdr-dev flow found."
2. Re-check `$CTL backend` and pane ids against `$CTL list`; re-resolve if the
   backend changed or a recorded id prints `unknown`.
3. `git_repo`: confirm recorded worktrees with `git worktree list`; missing →
   re-create with `prepare-worktree.sh` (`base_sha` / `merge_commit` from state).
4. For any `*_dispatched` step, `$CTL status` the pane it waits on: `working`
   → background wait again, END TURN; `blocked` → `references/panes.md` ›
   Approvals; `done`/`idle` → the output file counts only if its first line is the latest
   `dispatch_id`, then continue at:

   | `step` | Pane | Continue at |
   |---|---|---|
   | `brief_review_dispatched` | reviewer | Phase 1 step 5 (arbitrate) |
   | `dev_dispatched`, `fix_dispatched` | worker | Phase 3 |
   | `review_dispatched` | reviewer | Phase 4 |
   | `tuning_dispatched` | worker | Phase 4.5 step 4 |
   | `tuning_review_dispatched` | reviewer | Phase 4.5 step 6 |

   State without `dispatch_seq` (older flow) → verify via git, then
   re-dispatch the pending step with a fresh id.
5. `requirement_confirmed` → Phase 2. `done` → nothing pending; report the last
   outcome.
