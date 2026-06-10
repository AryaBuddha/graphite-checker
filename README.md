# Graphite Checker

A lightweight, native macOS menu bar app for monitoring your active
[Graphite](https://graphite.com) stacks at a glance — with the CI status of
each stack's **bottom-most unpassed layer** front and center, and one-click
links to every PR on GitHub and Graphite.

No Electron, no Dock icon, no extra auth. A single ~2 MB native SwiftUI
binary that reads everything it needs through the `gh` CLI you're already
logged into.

## Why

When you work with stacked PRs, the question you ask twenty times a day is:
*"what's blocking the bottom of my stack?"* — because that's the PR that has
to land first. Checking that means tabbing to GitHub or Graphite, finding the
stack, and scanning each layer.

Graphite Checker puts the answer in your menu bar:

- The **icon itself** changes when anything is failing or running, so you
  know before you click.
- Each stack row shows the status of the **lowest layer that hasn't passed
  CI** — the thing actually blocking the merge train.
- Expanding a stack shows every layer with its own CI status, one click from
  the PR page.

## Features

- **Menu bar native** — built with SwiftUI's `MenuBarExtra`. No Dock icon
  (`LSUIElement`), instant launch, tiny memory footprint.
- **Status-aware icon** — red ✕ when any visible stack has failing CI,
  a spinner-style glyph when checks are running, a plain stacks glyph when
  everything is green.
- **Bottom-most-unpassed CI status** per stack: `✕ failed @ <branch>`,
  `● running @ <branch>`, `– no checks @ <branch>`, or `✓ all passed`,
  with a colored status bar on each row.
- **Accordion expansion** — click a stack to unfold its layers (top of stack
  → trunk). Each layer shows its CI icon, branch, PR title, number, and a
  draft badge where relevant. Click any layer to open its GitHub PR page.
- **Graphite deep link** — every stack row has a button that opens the stack
  in the Graphite web app.
- **Ticket-first titles** — stack titles show the ticket ID (e.g. `WAY-2185`)
  extracted from the PR title or branch name, falling back to the branch name
  when there's no ticket pattern.
- **Sane volume handling** — stacks sort by most recent activity; the
  dropdown shows the 15 freshest with a "Show all (N)" expander for the long
  tail.
- **Fresh data, gentle polling** — refreshes every 2 minutes in the
  background and immediately when you open the dropdown (debounced). On
  network/auth failure it keeps the last good data and shows an error banner
  instead of blanking.

## Requirements

- **macOS 14 (Sonoma) or later**
- **[`gh` CLI](https://cli.github.com)** installed and authenticated:
  `gh auth login`. That's the only credential the app uses.
- Swift toolchain to build (Xcode **not** required — Command Line Tools are
  enough: `xcode-select --install`).

## Install

```sh
git clone https://github.com/AryaBuddha/graphite-checker.git
cd graphite-checker
./make-app.sh
mv "Graphite Checker.app" /Applications/
open "/Applications/Graphite Checker.app"
```

To start it automatically at login: **System Settings → General →
Login Items** → add Graphite Checker.

> **Note:** the app is unsigned (personal/local build). If Gatekeeper
> complains on first launch, right-click the app → Open.

## How it works

### Data source

One paginated GraphQL query through your authenticated `gh` CLI:

```
viewer.pullRequests(states: OPEN) {
  number, title, isDraft, headRefName, baseRefName,
  repository.nameWithOwner, url, updatedAt,
  commits(last: 1) { statusCheckRollup { state } }
}
```

No Graphite API token, no GitHub PAT to manage, no OAuth dance. If `gh pr
list` works in your terminal, the app works. The app probes the standard
Homebrew/system install paths for `gh`, so it behaves the same whether
launched from a terminal or Finder.

### Stack reconstruction

Graphite stacks are just chains of PRs whose base branches point at each
other, so the app rebuilds them from branch topology, per repository:

- PR **B** is stacked on PR **A** when `B.baseRefName == A.headRefName` and
  both are open.
- A PR whose base matches no other open PR's head is a **root** (based on
  trunk — `main`, `develop`, or Graphite's synthetic `graphite-base/<n>`
  branches that appear while a parent is merging).
- Forked stacks (one branch with multiple children) are walked depth-first,
  siblings ordered by PR number, with per-layer indentation.
- Invariant: **every open PR appears in exactly one stack, exactly once** —
  even pathological base↔head cycles are handled.
- Standalone PRs show as 1-layer stacks, so this doubles as a complete
  open-PR dashboard.

### CI semantics

For each stack the app walks layers bottom-up and reports the **first layer
whose check rollup isn't `SUCCESS`**:

| Rollup state        | Shown as                  |
| ------------------- | ------------------------- |
| `FAILURE` / `ERROR` | 🔴 `✕ failed @ <branch>`  |
| `PENDING` / `EXPECTED` | 🟠 `● running @ <branch>` |
| no checks configured | ⚪ `– no checks @ <branch>` |
| all layers `SUCCESS` | 🟢 `✓ all passed`         |

This is deliberately bottom-up: the lowest unpassed layer is the one gating
the rest of the stack from merging.

## Architecture

```
Sources/GraphiteCheckerCore/      # logic library — fully unit-tested
  Models.swift                    #   CIStatus, PullRequest, StackLayer,
                                  #   Stack (status, displayTitle, graphiteURL)
  StackBuilder.swift              #   pure fn: [PullRequest] -> [Stack]
  GitHubClient.swift              #   locates gh, runs the GraphQL query,
                                  #   decodes paginated --slurp output
  StacksStore.swift               #   @Observable state: refresh loop,
                                  #   debounce, error handling, display cap
Sources/GraphiteChecker/          # app — thin SwiftUI layer
  GraphiteCheckerApp.swift        #   MenuBarExtra scene + status icon
  Views/StackListView.swift       #   list, expander, error banner, footer
  Views/StackRowView.swift        #   collapsed row, accordion layers, links
Tests/GraphiteCheckerTests/       # executable test runner
```

The interesting logic (topology reconstruction, bottom-most-unpassed
computation, page decoding, store behavior) lives in pure, deterministic
functions in `GraphiteCheckerCore`, behind a `PRFetching` protocol so tests
run against fakes — no network, no gh.

## Development

```sh
swift run GraphiteChecker        # run the menu bar app from source
swift run GraphiteCheckerTests   # run the unit test suite
./make-app.sh                    # release build + .app bundle
```

Tests use a small custom harness (a plain executable target) rather than
XCTest, so the suite runs on machines with only Command Line Tools — no
Xcode install needed.

## Troubleshooting

- **"gh CLI not found"** — install it (`brew install gh`) in one of the
  standard locations (`/opt/homebrew/bin`, `/usr/local/bin`, `/usr/bin`).
- **Auth errors in the banner** — run `gh auth login` (or `gh auth refresh`)
  in a terminal; the app picks it up on the next refresh.
- **A stack looks "split"** — Graphite retargets PRs onto
  `graphite-base/<n>` branches while a parent merges; during that window the
  upper portion of the stack is legitimately a separate chain on GitHub. It
  reunifies on the next restack/sync.
- **Rate limits** — a full refresh is ~2 requests per 100 open PRs, every
  2 minutes. That's far inside GitHub's 5,000 points/hour GraphQL budget.

## Limitations (v1)

- Read-only: it won't restack, merge, or comment for you.
- Shows PRs **you authored** (the `viewer`), not arbitrary teammates'.
- No notifications on status change — it's a glanceable dashboard, not a
  pager.
