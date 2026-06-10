# Graphite Checker — Design

**Date:** 2026-06-10
**Status:** Approved

## Overview

A native macOS menu bar app that shows all of the user's active Graphite stacks
with CI status at a glance. Clicking a stack expands it accordion-style to show
each layer (PR) with its own CI status and a link to its GitHub PR page.

"Lightweight" is a hard requirement: native Swift/SwiftUI, no Dock icon,
~tens of MB of RAM, instant launch.

## Form factor

- **Menu bar app** (`MenuBarExtra`, window style), `LSUIElement` — no Dock icon.
- Menu bar icon conveys aggregate status before clicking:
  - **Red** if any displayed stack has a failing bottom-most unpassed layer.
  - **Yellow** if none failing but at least one has CI running/pending.
  - **Monochrome/default** when all displayed stacks are fully green.
- Requires macOS 13+ (machine runs newer; fine).

## Data source

- Shell out to the user's already-authenticated **`gh` CLI** (v2.92 confirmed,
  logged in as `AryaBuddha`). No Graphite API, no separate auth.
- One GraphQL query against `viewer.pullRequests(states: OPEN)`, paginated
  (50/page; user currently has ~164 open PRs → ~4 pages), fetching per PR:
  - `number`, `title`, `isDraft`, `headRefName`, `baseRefName`,
    `repository.nameWithOwner`, `url`, `updatedAt`,
    `commits(last: 1) … statusCheckRollup.state`
    (values: `SUCCESS`, `FAILURE`, `ERROR`, `PENDING`, `EXPECTED`, or null when
    no checks are configured).

## Stack reconstruction

- Group PRs by repository.
- Within a repo, chain by branch topology: PR B is stacked on PR A when
  `B.baseRefName == A.headRefName` and both are open.
- A PR whose base branch matches no other open PR's head branch is a **root**
  (its base is trunk: `main`, `develop`, etc.).
- A stack = a root plus the chain of PRs above it. Standalone PRs are 1-layer
  stacks (user chose to include all open PRs).
- Forked stacks (a branch with multiple open children) are an edge case. v1
  rule: the stack's layer list is a depth-first walk of the tree from the
  root, so siblings appear sequentially after their shared parent; depth is
  shown per layer. Invariant: every open PR appears in exactly one stack,
  exactly once — never dropped, never duplicated.
- Stack display name: bottom (root) PR's head branch name. Layer count shown
  alongside.
- Sort stacks by the max `updatedAt` across their PRs, descending.

## CI semantics (core feature)

For each stack, the collapsed row shows the status of the **bottom-most
unpassed layer**: walk layers from the bottom (closest to trunk) upward and
report the first whose rollup is not `SUCCESS`:

- `FAILURE`/`ERROR` → red `✕ failed @ <branch>`
- `PENDING`/`EXPECTED` → yellow `● running @ <branch>`
- `null` (no checks) → gray `– no checks @ <branch>`
- All layers `SUCCESS` → green `✓ all passed`

## UI

- Dropdown lists the **15 most recently updated stacks**, with a
  **"Show all (N)"** expander at the bottom revealing the rest (scrollable).
- Each collapsed row: stack name, layer count, bottom-most-unpassed CI status,
  colored left border matching status.
- Clicking a row toggles **accordion expansion in place**: layers listed
  top-of-stack → trunk, each showing branch name, PR number, its own CI icon.
  Clicking a layer opens its GitHub PR page in the default browser
  (`NSWorkspace.shared.open`). A trunk row (e.g. `develop`) is shown grayed at
  the bottom for orientation, not clickable.
- Footer: last-refreshed time, manual refresh button, quit button.
- Draft PRs are shown with a "draft" tag but otherwise treated normally.

## Refresh

- Background timer every **2 minutes** + immediate refresh when the dropdown
  opens (debounced so opening twice quickly doesn't double-fetch).
- On fetch failure (network, `gh` error): keep last good data, show a stale
  indicator with the error hint (e.g. "gh not authenticated — run gh auth
  login"). Never blank the list on a transient failure.
- If `gh` is missing entirely: menu shows a setup message instead of stacks.

## Architecture

Swift Package Manager executable target (no Xcode project):

```
Sources/GraphiteChecker/
  GraphiteCheckerApp.swift   — @main, MenuBarExtra, status-colored icon
  Models.swift               — PullRequest, StackLayer, Stack, CIStatus
  GitHubClient.swift         — runs `gh api graphql`, decodes JSON, paginates
  StackBuilder.swift         — pure function: [PullRequest] → [Stack]
  StacksStore.swift          — @Observable state: stacks, refresh loop, errors
  Views/
    StackListView.swift      — capped list + show-all expander + footer
    StackRowView.swift       — collapsed row + accordion layer rows
Tests/GraphiteCheckerTests/
  StackBuilderTests.swift    — chaining + bottom-most-unpassed fixtures
```

- `StackBuilder` and the bottom-most-unpassed computation are **pure
  functions** — the only logic with real failure modes, and fully unit-tested
  (chains, standalone PRs, forked stacks, all-green, mid-stack failure,
  no-checks layers).
- `GitHubClient` is behind a protocol so the store can be tested with fakes.

## Build & distribution

- `swift build -c release` + a small `make-app.sh` script that assembles
  `Graphite Checker.app` (binary + Info.plist with `LSUIElement=true` + icon).
- User drops it in `/Applications` and optionally adds it to Login Items.
- No code signing/notarization needed for personal local use.

## Out of scope (v1)

- Graphite API integration (GitHub topology is the source of truth).
- Review/merge status, mergeability, comment counts.
- Notifications on CI state change.
- Acting on stacks (restack, merge) — read-only viewer.
