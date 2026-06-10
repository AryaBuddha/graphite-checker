# Graphite Checker

Lightweight macOS menu bar app showing your active Graphite stacks with the
CI status of each stack's bottom-most unpassed layer. Expand a stack to see
every layer with a link to its GitHub PR.

## Requirements

- macOS 14+
- [`gh` CLI](https://cli.github.com) installed and authenticated (`gh auth login`)

## Build & install

```sh
./make-app.sh
mv "Graphite Checker.app" /Applications/
open "/Applications/Graphite Checker.app"
```

To start at login: System Settings → General → Login Items → add
Graphite Checker.

## How it works

- Fetches all open PRs you authored via `gh api graphql` (paginated).
- Rebuilds stacks from branch topology: a PR based on another open PR's head
  branch is stacked on it.
- Collapsed rows show the status of the bottom-most layer that hasn't passed
  CI (red failed / orange running / green all passed).
- Refreshes every 2 minutes and whenever you open the dropdown.

## Development

```sh
swift run GraphiteCheckerTests   # unit tests (custom harness — no XCTest on
                                 # machines with Command Line Tools only)
swift run GraphiteChecker        # run the menu bar app from source
```
