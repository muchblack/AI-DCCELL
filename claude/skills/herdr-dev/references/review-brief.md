# Review Brief and Verdict Format

## Contents of `review-brief.md`

1. `dispatch_id` line and the no-herdr / no-delegation line (`flow.md` Phase 2 step 1).
2. The reviewer's working directory (`cd` there first, verify `pwd` and
   `git log -1`, block on mismatch) and the **same execution-environment
   constraints as the dev brief** (container wrapper, test commands): the
   reviewer re-runs tests and a bare host command may fail by design.
3. Requirement Brief with acceptance criteria, and the source itself: issue id
   plus `source-issue.md` path, or the doc path. Not a summary.
4. Scope: `<base_sha>..<merge-commit>`, the **whole task, every round**. On a
   re-review add the increment `<previous merge>..<merge-commit>` so prior
   findings can be confirmed; a PASS still certifies the whole task. (Phase
   4.5's confirmation review is the one exception.)
5. Change manifest (`git diff --stat <base_sha>..<merge-commit>`), to be opened
   file by file, including added files.
6. The worker's TDD evidence.
7. main's `/linus-review` score and notes; invite the reviewer to confirm,
   dispute or add.
8. The axes, priority focus, finding rules and verdict format below.

## Axes (an explicit verdict for each)

- **(a) quality** — taste, correctness, maintainability: data structures, edge
  cases, no needless complexity.
- **(b) spec** — diff vs the requirement item by item; unimplemented, partial
  or unrequested behaviour is a FIX finding.
- **(c) tdd** — tests cover public behaviour at the declared seams, credible
  RED/GREEN per slice, full suite passes.
- **(d) security** — a hard gate, on evidenced findings only.
- **(e) perf** — execution and database queries.

## Priority focus

Bucket `git diff --name-only <base_sha>..<merge-commit>` and paste **only the
matching rows**. Extension not listed → the language-neutral list, plus the
reviewer's own knowledge of that stack.

| Bucket | Path match | Security tells | Correctness/DB/perf tells |
|---|---|---|---|
| PHP/Laravel | `**/*.php` | `DB::raw`/`whereRaw` interpolation instead of bindings; mass assignment vs fillable/guarded; route binding or `find($id)` on an owned model with no policy/`authorize()` or owner/tenant scope; `unserialize()`, dynamic `eval`/`include` on attacker-reachable data | Eloquent N+1 (missing `with()`), `->get()` without pagination on a possibly large table |
| JS/TS/frontend | `**/*.{js,ts,jsx,tsx,vue}` | `dangerouslySetInnerHTML`/`innerHTML` from unescaped input; URLs/HTML built by concatenation; unhandled rejection on a path with side effects | loops re-fetching per item instead of batching |
| Vue (with the row above) | `**/*.vue` | `v-html` on content a user or admin can edit, without server- or client-side sanitizing; `:href`/`:src` from user data with no scheme check (`javascript:`) | destructured `defineProps` losing reactivity (Vue < 3.5); index as `:key` on a list that reorders or deletes; mutated props; timers, listeners or subscriptions not removed on unmount |
| SQL/mapper | `**/*.sql`, `**/*mapper*.xml` | concatenated SQL instead of bound parameters, especially dynamic `LIKE`/`IN` | missing WHERE, missing LIMIT/pagination on a large table |
| Go | `**/*.go` | SQL/shell/paths built from untrusted input; `math/rand` for tokens or session ids | goroutine/resource leak on early return, unreleased `sql.Rows`/lock |

Language-neutral, always included:

- **Security**
  - authz enforced on the server; ids from the request checked against the
    authenticated user/tenant (IDOR/BOLA)
  - untrusted input reaching a query, shell, template or eval sink
  - outbound URLs from untrusted input without scheme/host/private-network
    limits (SSRF)
  - uploads trusted by client name/extension/MIME instead of server-side type
    checks and generated paths
  - token verification that skips algorithm pinning, `exp`, `aud` or `iss`
  - secrets in source, committed config, logs or error output; predictable
    randomness for tokens or session ids
  - the same state change reachable by a second path (API/UI, bulk,
    import/export, job/console) with a weaker or no per-item check
  - check-then-act without a lock/atomic update on money, quota, approval or
    state-machine steps
  - soft-deleted/revoked records still reachable (`withTrashed`, route
    binding, restore re-granting access)
  - cache/queue/storage keys that omit tenant or owner
- **Runtime** — hot-path complexity, unbounded loops/recursion, blocking I/O on
  a request path without timeout, resources not released or awaited on every
  path.
- **Error handling** — failures hidden from the caller: an empty or log-only
  `catch` on a path that must succeed, an error turned into `[]`/`null`/a
  default, a write sequence that can fail halfway without rollback.
- **Database** — N+1, full scans (no usable WHERE/index), unbounded result
  sets, repeated identical subqueries, transactions left open on an early
  return or exception.

## Finding rules

- **Evidence, not suspicion**: name the reachable input/caller and the
  concrete consequence. Cannot confirm the full context → prefer not
  reporting. No demonstrated exploit or reachable path → 🟡 at most.
- Already caught by the project's static analysis (Larastan/PHPStan,
  ESLint/tsc, staticcheck/go vet) → don't re-report, unless the diff shows a
  consequence the tool doesn't express.
- Every evidence cell starts with `EXTRACTED:` (a file:line read, or a command
  run and its output) or `INFERRED:` (reasoned). Only `EXTRACTED` can be
  CRITICAL.
- **Security gate** (adapted from cloudflare/security-audit-skill): name all
  six — lower-trust principal, input/action it controls, intended control,
  boundary crossed, affected principal/resource, concrete result. One missing
  → not a finding. Never a finding: a checklist deviation, a missing extra
  layer when another already blocks the attack, same-principal self-impact,
  guessed deployment/proxy/IAM behaviour.

| Class | Meaning | Maps to |
|---|---|---|
| `confirmed` critical | unauthenticated code execution, full data-store access, arbitrary account takeover | CRITICAL |
| `confirmed` high | fully defeats an explicit control: auth bypass, cross-tenant/user read or write, stored XSS on others, authenticated code execution | CRITICAL |
| `confirmed` medium | real violation, limited blast radius or uncommon preconditions | 🟡 |
| `confirmed` low | non-secret internals disclosed, or high effort for minimal gain | 🟡 |
| `needs_validation` | source-grounded, blocked on one fact outside the repo; state the fact and a safe check, no severity | 🟡 |
| `rejected` | disproved | omit |

High vs medium: does it *fully defeat* the control? If the concrete damage
can't be stated, it is lower than it feels.

## Verdict format (`verdict.md`)

```
dispatch_id: <id from the review brief>
reviewed_sha: <merge commit actually checked out>
verdict: PASS | FIX | BLOCKED

## Axes
(a) quality: PASS|FIX  (b) spec: …  (c) tdd: …  (d) security: …  (e) perf: …

## Findings
| id | axis | class | path:line | evidence | fix |
|----|------|-------|-----------|----------|-----|
| F1 | b | CRITICAL | app/X.php:42 | EXTRACTED: <file:line read / command + output> | <concrete fix> |
| F2 | a | 🟡 | ... | INFERRED: <assumption, why unconfirmed> | ... |

## Coverage
files opened, acceptance criteria checked, commands run + results

## Limitations
what could not be checked and why ("none" is fine)
```

Findings are ranked by severity. Zero findings is a valid PASS.

**main accepts a verdict only if** `dispatch_id` is the latest and
`reviewed_sha` equals `merge_commit` in state; `PASS` has no CRITICAL row;
`FIX` has at least one; every CRITICAL is `EXTRACTED`; `BLOCKED` names the
missing evidence under Limitations. Otherwise send a one-line correction;
never interpret it.
