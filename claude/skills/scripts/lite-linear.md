# lite-linear conventions (shared by to-spec, to-tickets, herdr-dev, herdr-mkt)

The issue tracker is **lite-linear**, reached only through the `lite-linear` MCP
server (`mcp__lite-linear__*`). Never fall back to the official `linear` /
`linear-personal` servers; if `lite-linear` is missing in this agent, stop and
tell the user.

## 1. Workspace

Run `bash ~/.claude/skills/scripts/linear-ws.sh [<project>]` (omit `<project>`
to derive it from the git repo; pass it for a repo that doesn't exist yet).
It prints the `workspace_key` (e.g. `personal`, `longyou`). Pass that
`workspace_key` on **every** lite-linear call. `unknown <project>` → ask the
user which workspace, append `<project><TAB><workspace_key>` to
`~/.config/linear-workspaces.tsv`, rerun. A call returning `NOT_FOUND` for the
workspace itself → stop and tell the user; never try another key.

## 2. Project

`list_projects(workspace_key)` → match the repo's directory name (or git remote
name) against project `name` (case-insensitive). Exactly one match → use its
`key` as `project_key`. None or several → ask the user; don't guess. If the
right one doesn't exist, propose a `key` and `name` and create it with
`save_project` only after the user agrees; on an uncertain result check
`list_projects` before resending. Work derived from an existing issue reuses
that issue's `project_key`.

## 3. Label

`list_labels(workspace_key)` → take the `id` of `ready-for-agent` and pass it in
`save_issue` `label_ids` (label ids differ per workspace — never hardcode
one). Missing → stop and ask the user to create it; labels can't be created
over MCP.

## 4. Issues

- Identifiers look like `<PROJECT_KEY>-<n>` (e.g. `TWCAMP-4`); `get_issue` and
  other `id` params accept them.
- Create: `save_issue(workspace_key, project_key, title, description,
  label_ids, priority, request_id)`. Use a fresh `request_id` per new issue and
  reuse it when retrying an uncertain create (safe, idempotent).
- Update: `get_issue` first for the current `version`, then
  `save_issue(workspace_key, id, version, <changed fields>)`. `VERSION_CONFLICT`
  → re-read and retry once.
- Status is a fixed set: `backlog`, `todo`, `in_progress`, `paused`, `done`,
  `canceled`. `paused` = started, then deliberately put on hold.
  There is no "In Review" — use `in_progress` for work awaiting review/push.
- Priority: `0` none, `1` urgent, `2` high, `3` medium, `4` low.
- `get_issue` already returns `comments`, `blocks`, `blocked_by`, `relates`,
  `children` — no extra relation call needed.
- `list_issues(workspace_key, project_key, status, label, query, limit,
  cursor)` filters one status at a time; follow `next_cursor` until null.

## 5. Comments and relations

- `save_comment(workspace_key, issue_id, body)` is **not idempotent**: on an
  uncertain result, `get_issue` and check `comments` before resending.
- Blocking edge: `manage_relation(workspace_key, action: "add", type: "blocks",
  issue_id: <blocker>, related_issue_id: <blocked>)` — `issue_id` blocks
  `related_issue_id`. Repeating it is safe; a cycle is rejected.
- Parent/child: `save_issue` `parent_id` (the parent issue's numeric `id` from
  `get_issue`).

## 6. Links

There is no issue URL field. Report the identifier plus its web link,
`https://myplan.webotopia.work/w/<workspace_key>/issues/<identifier>`.
