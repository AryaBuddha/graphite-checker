# Graphite Checker Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Native macOS menu bar app showing active Graphite stacks with the CI status of each stack's bottom-most unpassed layer, expandable to per-layer PR links.

**Architecture:** SwiftUI `MenuBarExtra` app built as a Swift Package Manager executable. Data comes from the user's authenticated `gh` CLI via one paginated GraphQL query; pure functions rebuild stacks from PR base→head branch topology. An `@Observable` store refreshes every 2 minutes and on dropdown open.

**Tech Stack:** Swift 5.9+ / SwiftUI / macOS 14+, XCTest, `gh` CLI (subprocess), no third-party dependencies.

**Spec:** `docs/superpowers/specs/2026-06-10-graphite-checker-design.md`

---

## File Structure

```
Package.swift
Sources/GraphiteChecker/
  GraphiteCheckerApp.swift   — @main, MenuBarExtra scene, status-colored icon
  Models.swift               — CIStatus, PullRequest, StackLayer, Stack, StackStatus
  StackBuilder.swift         — pure: [PullRequest] → [Stack]
  GitHubClient.swift         — locates gh, runs `gh api graphql`, decodes pages
  StacksStore.swift          — @Observable state: stacks, refresh loop, errors
  Views/
    StackListView.swift      — capped list, show-all expander, error banner, footer
    StackRowView.swift       — collapsed row + accordion layer rows + trunk row
Tests/GraphiteCheckerTests/
  ModelTests.swift           — CIStatus mapping + Stack.status (bottom-most unpassed)
  StackBuilderTests.swift    — topology chaining fixtures
  GitHubClientTests.swift    — decodePages JSON fixture
  StacksStoreTests.swift     — refresh success/failure with fake fetcher, aggregate status
make-app.sh                  — assembles "Graphite Checker.app" from release build
README.md                    — install + usage
```

---

### Task 1: Swift package scaffold

**Files:**
- Create: `Package.swift`
- Create: `Sources/GraphiteChecker/main.swift` (placeholder, replaced in Task 6)
- Create: `Tests/GraphiteCheckerTests/ModelTests.swift` (placeholder test)

- [ ] **Step 1: Write `Package.swift`**

```swift
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "GraphiteChecker",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "GraphiteChecker",
            path: "Sources/GraphiteChecker"
        ),
        .testTarget(
            name: "GraphiteCheckerTests",
            dependencies: ["GraphiteChecker"],
            path: "Tests/GraphiteCheckerTests"
        ),
    ]
)
```

- [ ] **Step 2: Write placeholder entry point**

`Sources/GraphiteChecker/main.swift`:

```swift
// Placeholder entry point — replaced by GraphiteCheckerApp.swift in Task 6.
print("graphite-checker placeholder")
```

- [ ] **Step 3: Write a trivial test so the test target builds**

`Tests/GraphiteCheckerTests/ModelTests.swift`:

```swift
import XCTest
@testable import GraphiteChecker

final class ModelTests: XCTestCase {
    func testScaffold() {
        XCTAssertTrue(true)
    }
}
```

- [ ] **Step 4: Verify build and tests**

Run: `swift test 2>&1 | tail -5`
Expected: `Test Suite 'All tests' passed` (1 test).

- [ ] **Step 5: Commit**

```bash
git add Package.swift Sources Tests
git commit -m "feat: scaffold Swift package for Graphite Checker"
```

---

### Task 2: Models — CIStatus mapping and bottom-most-unpassed stack status

**Files:**
- Create: `Sources/GraphiteChecker/Models.swift`
- Modify: `Tests/GraphiteCheckerTests/ModelTests.swift` (replace placeholder)

- [ ] **Step 1: Write failing tests**

Replace `Tests/GraphiteCheckerTests/ModelTests.swift` with:

```swift
import XCTest
@testable import GraphiteChecker

// Shared fixture builder used across test files.
func pr(
    _ number: Int,
    head: String,
    base: String,
    repo: String = "acme/app",
    ci: CIStatus = .success,
    updated: TimeInterval = 0,
    isDraft: Bool = false
) -> PullRequest {
    PullRequest(
        number: number,
        title: "PR \(number)",
        isDraft: isDraft,
        headRefName: head,
        baseRefName: base,
        repo: repo,
        url: URL(string: "https://github.com/\(repo)/pull/\(number)")!,
        updatedAt: Date(timeIntervalSince1970: updated),
        ciStatus: ci
    )
}

func stack(layers prs: [PullRequest]) -> Stack {
    Stack(
        repo: prs[0].repo,
        name: prs[0].headRefName,
        trunk: prs[0].baseRefName,
        layers: prs.enumerated().map { StackLayer(pr: $0.element, depth: $0.offset) }
    )
}

final class ModelTests: XCTestCase {
    // MARK: CIStatus mapping from GraphQL statusCheckRollup.state

    func testCIStatusMapping() {
        XCTAssertEqual(CIStatus(rollupState: "SUCCESS"), .success)
        XCTAssertEqual(CIStatus(rollupState: "FAILURE"), .failure)
        XCTAssertEqual(CIStatus(rollupState: "ERROR"), .failure)
        XCTAssertEqual(CIStatus(rollupState: "PENDING"), .pending)
        XCTAssertEqual(CIStatus(rollupState: "EXPECTED"), .pending)
        XCTAssertEqual(CIStatus(rollupState: nil), CIStatus.none)
        XCTAssertEqual(CIStatus(rollupState: "SOMETHING_NEW"), CIStatus.none)
    }

    // MARK: Stack.status — bottom-most unpassed layer

    func testAllLayersPassedIsAllPassed() {
        let s = stack(layers: [
            pr(1, head: "a", base: "main", ci: .success),
            pr(2, head: "b", base: "a", ci: .success),
        ])
        XCTAssertEqual(s.status, .allPassed)
    }

    func testBottomFailureWins() {
        let s = stack(layers: [
            pr(1, head: "a", base: "main", ci: .failure),
            pr(2, head: "b", base: "a", ci: .pending),
        ])
        XCTAssertEqual(s.status, .failed(branch: "a"))
    }

    func testFirstUnpassedAboveGreenBottom() {
        let s = stack(layers: [
            pr(1, head: "a", base: "main", ci: .success),
            pr(2, head: "b", base: "a", ci: .failure),
            pr(3, head: "c", base: "b", ci: .pending),
        ])
        XCTAssertEqual(s.status, .failed(branch: "b"))
    }

    func testPendingReportedAsRunning() {
        let s = stack(layers: [
            pr(1, head: "a", base: "main", ci: .success),
            pr(2, head: "b", base: "a", ci: .pending),
        ])
        XCTAssertEqual(s.status, .running(branch: "b"))
    }

    func testNoChecksReported() {
        let s = stack(layers: [
            pr(1, head: "a", base: "main", ci: CIStatus.none),
            pr(2, head: "b", base: "a", ci: .success),
        ])
        XCTAssertEqual(s.status, .noChecks(branch: "a"))
    }

    func testLastUpdatedIsMaxAcrossLayers() {
        let s = stack(layers: [
            pr(1, head: "a", base: "main", updated: 100),
            pr(2, head: "b", base: "a", updated: 500),
        ])
        XCTAssertEqual(s.lastUpdated, Date(timeIntervalSince1970: 500))
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `swift test 2>&1 | tail -5`
Expected: compile error — `CIStatus`, `PullRequest`, `Stack`, `StackLayer` not found.

- [ ] **Step 3: Write `Sources/GraphiteChecker/Models.swift`**

```swift
import Foundation

/// CI state of a single PR, mapped from GraphQL `statusCheckRollup.state`.
enum CIStatus: Equatable, Sendable {
    case success
    case failure
    case pending
    case none

    init(rollupState: String?) {
        switch rollupState {
        case "SUCCESS": self = .success
        case "FAILURE", "ERROR": self = .failure
        case "PENDING", "EXPECTED": self = .pending
        default: self = .none
        }
    }
}

struct PullRequest: Equatable, Identifiable, Sendable {
    let number: Int
    let title: String
    let isDraft: Bool
    let headRefName: String
    let baseRefName: String
    let repo: String
    let url: URL
    let updatedAt: Date
    let ciStatus: CIStatus

    var id: String { "\(repo)#\(number)" }
}

struct StackLayer: Equatable, Identifiable, Sendable {
    let pr: PullRequest
    let depth: Int
    var id: String { pr.id }
}

/// Status shown on a collapsed stack row: the bottom-most unpassed layer.
enum StackStatus: Equatable, Sendable {
    case allPassed
    case failed(branch: String)
    case running(branch: String)
    case noChecks(branch: String)
}

struct Stack: Equatable, Identifiable, Sendable {
    let repo: String
    /// Root PR's head branch — the stack's display name.
    let name: String
    /// Root PR's base branch (trunk), shown grayed at the bottom when expanded.
    let trunk: String
    /// Depth-first from the root: layers[0] is the bottom of the stack.
    let layers: [StackLayer]

    var id: String { "\(repo)/\(name)" }

    var lastUpdated: Date {
        layers.map(\.pr.updatedAt).max() ?? .distantPast
    }

    /// Walk from the bottom up; report the first layer that hasn't passed.
    var status: StackStatus {
        for layer in layers {
            switch layer.pr.ciStatus {
            case .success: continue
            case .failure: return .failed(branch: layer.pr.headRefName)
            case .pending: return .running(branch: layer.pr.headRefName)
            case .none: return .noChecks(branch: layer.pr.headRefName)
            }
        }
        return .allPassed
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `swift test 2>&1 | tail -5`
Expected: all tests pass.

- [ ] **Step 5: Commit**

```bash
git add Sources/GraphiteChecker/Models.swift Tests/GraphiteCheckerTests/ModelTests.swift
git commit -m "feat: models with CI mapping and bottom-most-unpassed status"
```

---

### Task 3: StackBuilder — rebuild stacks from PR branch topology

**Files:**
- Create: `Sources/GraphiteChecker/StackBuilder.swift`
- Create: `Tests/GraphiteCheckerTests/StackBuilderTests.swift`

- [ ] **Step 1: Write failing tests**

`Tests/GraphiteCheckerTests/StackBuilderTests.swift`:

```swift
import XCTest
@testable import GraphiteChecker

final class StackBuilderTests: XCTestCase {
    func testLinearChain() {
        let stacks = StackBuilder.buildStacks(from: [
            pr(3, head: "c", base: "b"),
            pr(1, head: "a", base: "main"),
            pr(2, head: "b", base: "a"),
        ])
        XCTAssertEqual(stacks.count, 1)
        let s = stacks[0]
        XCTAssertEqual(s.name, "a")
        XCTAssertEqual(s.trunk, "main")
        XCTAssertEqual(s.layers.map(\.pr.number), [1, 2, 3])
        XCTAssertEqual(s.layers.map(\.depth), [0, 1, 2])
    }

    func testStandalonePRIsOneLayerStack() {
        let stacks = StackBuilder.buildStacks(from: [pr(7, head: "solo", base: "develop")])
        XCTAssertEqual(stacks.count, 1)
        XCTAssertEqual(stacks[0].layers.count, 1)
        XCTAssertEqual(stacks[0].name, "solo")
        XCTAssertEqual(stacks[0].trunk, "develop")
    }

    func testSameBranchNamesInDifferentReposAreSeparateStacks() {
        let stacks = StackBuilder.buildStacks(from: [
            pr(1, head: "a", base: "main", repo: "acme/app"),
            pr(2, head: "b", base: "a", repo: "acme/app"),
            pr(3, head: "a", base: "main", repo: "acme/other"),
        ])
        XCTAssertEqual(stacks.count, 2)
        let app = stacks.first { $0.repo == "acme/app" }!
        let other = stacks.first { $0.repo == "acme/other" }!
        XCTAssertEqual(app.layers.count, 2)
        XCTAssertEqual(other.layers.count, 1)
    }

    func testForkedStackDepthFirstSiblingsAfterParent() {
        let stacks = StackBuilder.buildStacks(from: [
            pr(1, head: "a", base: "main"),
            pr(3, head: "c", base: "a"),
            pr(2, head: "b", base: "a"),
        ])
        XCTAssertEqual(stacks.count, 1)
        let s = stacks[0]
        // Siblings ordered by PR number after their shared parent.
        XCTAssertEqual(s.layers.map(\.pr.number), [1, 2, 3])
        XCTAssertEqual(s.layers.map(\.depth), [0, 1, 1])
    }

    func testEveryPRAppearsExactlyOnceEvenWithCycle() {
        // Pathological base<->head cycle must not crash, drop, or duplicate.
        let stacks = StackBuilder.buildStacks(from: [
            pr(1, head: "x", base: "y"),
            pr(2, head: "y", base: "x"),
        ])
        let allNumbers = stacks.flatMap { $0.layers.map(\.pr.number) }.sorted()
        XCTAssertEqual(allNumbers, [1, 2])
    }

    func testStacksSortedByMostRecentActivity() {
        let stacks = StackBuilder.buildStacks(from: [
            pr(1, head: "old", base: "main", updated: 100),
            pr(2, head: "fresh", base: "main", updated: 900),
            pr(3, head: "mid", base: "fresh", updated: 200),
        ])
        XCTAssertEqual(stacks.map(\.name), ["fresh", "old"])
        // Stack recency is the max across its layers.
        XCTAssertEqual(stacks[0].lastUpdated, Date(timeIntervalSince1970: 900))
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `swift test 2>&1 | tail -5`
Expected: compile error — `StackBuilder` not found.

- [ ] **Step 3: Write `Sources/GraphiteChecker/StackBuilder.swift`**

```swift
import Foundation

enum StackBuilder {
    /// Rebuild Graphite stacks from open-PR branch topology.
    /// Within a repo, PR B sits on PR A when B.baseRefName == A.headRefName.
    /// Invariant: every input PR appears in exactly one stack, exactly once.
    static func buildStacks(from prs: [PullRequest]) -> [Stack] {
        var stacks: [Stack] = []
        let byRepo = Dictionary(grouping: prs, by: \.repo)

        for (repo, repoPRs) in byRepo {
            let headBranches = Set(repoPRs.map(\.headRefName))
            var children = Dictionary(grouping: repoPRs, by: \.baseRefName)
            for key in children.keys {
                children[key]?.sort { $0.number < $1.number }
            }

            let roots = repoPRs
                .filter { !headBranches.contains($0.baseRefName) }
                .sorted { $0.number < $1.number }

            var visited = Set<String>()

            func walk(_ pr: PullRequest, depth: Int, into layers: inout [StackLayer]) {
                guard !visited.contains(pr.id) else { return }
                visited.insert(pr.id)
                layers.append(StackLayer(pr: pr, depth: depth))
                for child in children[pr.headRefName] ?? [] {
                    walk(child, depth: depth + 1, into: &layers)
                }
            }

            func makeStack(root: PullRequest) -> Stack? {
                var layers: [StackLayer] = []
                walk(root, depth: 0, into: &layers)
                guard !layers.isEmpty else { return nil }
                return Stack(
                    repo: repo,
                    name: root.headRefName,
                    trunk: root.baseRefName,
                    layers: layers
                )
            }

            for root in roots {
                if let s = makeStack(root: root) { stacks.append(s) }
            }
            // PRs unreachable from any root (base<->head cycles): emit anyway
            // so the every-PR-exactly-once invariant holds.
            for orphan in repoPRs.sorted(by: { $0.number < $1.number })
            where !visited.contains(orphan.id) {
                if let s = makeStack(root: orphan) { stacks.append(s) }
            }
        }

        return stacks.sorted { $0.lastUpdated > $1.lastUpdated }
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `swift test 2>&1 | tail -5`
Expected: all tests pass.

- [ ] **Step 5: Commit**

```bash
git add Sources/GraphiteChecker/StackBuilder.swift Tests/GraphiteCheckerTests/StackBuilderTests.swift
git commit -m "feat: rebuild stacks from PR branch topology"
```

---

### Task 4: GitHubClient — gh subprocess + page decoding

**Files:**
- Create: `Sources/GraphiteChecker/GitHubClient.swift`
- Create: `Tests/GraphiteCheckerTests/GitHubClientTests.swift`

- [ ] **Step 1: Write failing decode test**

`Tests/GraphiteCheckerTests/GitHubClientTests.swift`:

```swift
import XCTest
@testable import GraphiteChecker

final class GitHubClientTests: XCTestCase {
    /// Two pages in `gh api graphql --paginate --slurp` format (a JSON array
    /// whose elements are full GraphQL responses).
    private let fixture = """
    [
      {"data": {"viewer": {"pullRequests": {
        "pageInfo": {"hasNextPage": true, "endCursor": "c1"},
        "nodes": [
          {
            "number": 3464,
            "title": "Add zoom controls",
            "isDraft": false,
            "headRefName": "arya/zoom",
            "baseRefName": "develop",
            "updatedAt": "2026-06-09T10:00:00Z",
            "url": "https://github.com/acme/app/pull/3464",
            "repository": {"nameWithOwner": "acme/app"},
            "commits": {"nodes": [{"commit": {"statusCheckRollup": {"state": "FAILURE"}}}]}
          }
        ]
      }}}},
      {"data": {"viewer": {"pullRequests": {
        "pageInfo": {"hasNextPage": false, "endCursor": null},
        "nodes": [
          {
            "number": 3465,
            "title": "DOCX zoom",
            "isDraft": true,
            "headRefName": "arya/docx-zoom",
            "baseRefName": "arya/zoom",
            "updatedAt": "2026-06-10T11:30:00Z",
            "url": "https://github.com/acme/app/pull/3465",
            "repository": {"nameWithOwner": "acme/app"},
            "commits": {"nodes": [{"commit": {"statusCheckRollup": null}}]}
          }
        ]
      }}}}
    ]
    """

    func testDecodePagesFlattensAndMaps() throws {
        let prs = try GitHubClient.decodePages(Data(fixture.utf8))
        XCTAssertEqual(prs.count, 2)

        XCTAssertEqual(prs[0].number, 3464)
        XCTAssertEqual(prs[0].repo, "acme/app")
        XCTAssertEqual(prs[0].headRefName, "arya/zoom")
        XCTAssertEqual(prs[0].baseRefName, "develop")
        XCTAssertEqual(prs[0].ciStatus, .failure)
        XCTAssertFalse(prs[0].isDraft)

        XCTAssertEqual(prs[1].number, 3465)
        XCTAssertEqual(prs[1].ciStatus, CIStatus.none) // null rollup = no checks
        XCTAssertTrue(prs[1].isDraft)
        XCTAssertEqual(
            prs[1].url,
            URL(string: "https://github.com/acme/app/pull/3465")
        )
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `swift test 2>&1 | tail -5`
Expected: compile error — `GitHubClient` not found.

- [ ] **Step 3: Write `Sources/GraphiteChecker/GitHubClient.swift`**

```swift
import Foundation

protocol PRFetching: Sendable {
    func fetchOpenPRs() async throws -> [PullRequest]
}

struct GitHubClientError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct GitHubClient: PRFetching {
    static let query = """
    query($endCursor: String) {
      viewer {
        pullRequests(states: OPEN, first: 100, after: $endCursor) {
          pageInfo { hasNextPage endCursor }
          nodes {
            number title isDraft headRefName baseRefName updatedAt url
            repository { nameWithOwner }
            commits(last: 1) { nodes { commit { statusCheckRollup { state } } } }
          }
        }
      }
    }
    """

    /// Apps launched from Finder don't inherit a shell PATH, so probe the
    /// usual install locations instead of relying on the environment.
    static func locateGH() -> String? {
        let candidates = [
            "/opt/homebrew/bin/gh",
            "/usr/local/bin/gh",
            "/usr/bin/gh",
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    func fetchOpenPRs() async throws -> [PullRequest] {
        guard let gh = Self.locateGH() else {
            throw GitHubClientError(
                message: "gh CLI not found — install it from https://cli.github.com"
            )
        }
        let data = try await runProcess(
            gh,
            args: ["api", "graphql", "--paginate", "--slurp", "-f", "query=\(Self.query)"]
        )
        return try Self.decodePages(data)
    }

    // MARK: Decoding

    private struct Page: Decodable {
        struct DataBox: Decodable { let viewer: Viewer }
        struct Viewer: Decodable { let pullRequests: Connection }
        struct Connection: Decodable { let nodes: [Node] }
        struct Node: Decodable {
            let number: Int
            let title: String
            let isDraft: Bool
            let headRefName: String
            let baseRefName: String
            let updatedAt: Date
            let url: URL
            let repository: Repo
            let commits: Commits
        }
        struct Repo: Decodable { let nameWithOwner: String }
        struct Commits: Decodable { let nodes: [CommitNode] }
        struct CommitNode: Decodable { let commit: Commit }
        struct Commit: Decodable { let statusCheckRollup: Rollup? }
        struct Rollup: Decodable { let state: String }
        let data: DataBox
    }

    static func decodePages(_ data: Data) throws -> [PullRequest] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let pages = try decoder.decode([Page].self, from: data)
        return pages.flatMap(\.data.viewer.pullRequests.nodes).map { node in
            PullRequest(
                number: node.number,
                title: node.title,
                isDraft: node.isDraft,
                headRefName: node.headRefName,
                baseRefName: node.baseRefName,
                repo: node.repository.nameWithOwner,
                url: node.url,
                updatedAt: node.updatedAt,
                ciStatus: CIStatus(
                    rollupState: node.commits.nodes.first?.commit.statusCheckRollup?.state
                )
            )
        }
    }

    // MARK: Subprocess

    private func runProcess(_ launchPath: String, args: [String]) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: launchPath)
                process.arguments = args
                let stdout = Pipe()
                let stderr = Pipe()
                process.standardOutput = stdout
                process.standardError = stderr
                do {
                    try process.run()
                    let outData = stdout.fileHandleForReading.readDataToEndOfFile()
                    let errData = stderr.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    if process.terminationStatus == 0 {
                        continuation.resume(returning: outData)
                    } else {
                        let message = String(data: errData, encoding: .utf8)?
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        continuation.resume(throwing: GitHubClientError(
                            message: message?.isEmpty == false
                                ? message! : "gh exited with status \(process.terminationStatus)"
                        ))
                    }
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `swift test 2>&1 | tail -5`
Expected: all tests pass.

- [ ] **Step 5: Smoke-test the real fetch path via a temporary snippet**

Temporarily replace the body of `Sources/GraphiteChecker/main.swift` with:

```swift
import Foundation

let sema = DispatchSemaphore(value: 0)
Task {
    do {
        let prs = try await GitHubClient().fetchOpenPRs()
        print("fetched \(prs.count) PRs")
        print("repos:", Set(prs.map(\.repo)).count)
    } catch {
        print("ERROR:", error.localizedDescription)
    }
    sema.signal()
}
sema.wait()
```

Run: `swift run 2>&1 | tail -3`
Expected: `fetched <N> PRs` where N ≈ 164 (the user's open PR count).
Then restore `main.swift` to the placeholder print (it is fully replaced in Task 6 anyway).

- [ ] **Step 6: Commit**

```bash
git add Sources/GraphiteChecker/GitHubClient.swift Tests/GraphiteCheckerTests/GitHubClientTests.swift Sources/GraphiteChecker/main.swift
git commit -m "feat: fetch open PRs via gh CLI with paginated GraphQL"
```

---

### Task 5: StacksStore — observable state, refresh, aggregate status

**Files:**
- Create: `Sources/GraphiteChecker/StacksStore.swift`
- Create: `Tests/GraphiteCheckerTests/StacksStoreTests.swift`

- [ ] **Step 1: Write failing tests**

`Tests/GraphiteCheckerTests/StacksStoreTests.swift`:

```swift
import XCTest
@testable import GraphiteChecker

private struct FakeFetcher: PRFetching {
    var result: Result<[PullRequest], GitHubClientError>
    func fetchOpenPRs() async throws -> [PullRequest] {
        try result.get()
    }
}

final class StacksStoreTests: XCTestCase {
    @MainActor
    func testRefreshSuccessPopulatesStacksAndClearsError() async {
        let store = StacksStore(fetcher: FakeFetcher(result: .success([
            pr(1, head: "a", base: "main", ci: .failure),
            pr(2, head: "b", base: "a", ci: .pending),
        ])))
        store.errorMessage = "stale error"

        await store.refresh(force: true)

        XCTAssertEqual(store.stacks.count, 1)
        XCTAssertNil(store.errorMessage)
        XCTAssertNotNil(store.lastRefreshed)
    }

    @MainActor
    func testRefreshFailureKeepsLastGoodDataAndSetsError() async {
        let store = StacksStore(fetcher: FakeFetcher(result: .success([
            pr(1, head: "a", base: "main"),
        ])))
        await store.refresh(force: true)
        XCTAssertEqual(store.stacks.count, 1)

        let failing = StacksStore(fetcher: FakeFetcher(
            result: .failure(GitHubClientError(message: "not authenticated"))
        ))
        failing.stacks = store.stacks
        await failing.refresh(force: true)

        XCTAssertEqual(failing.stacks.count, 1) // never blanked on failure
        XCTAssertEqual(failing.errorMessage, "not authenticated")
    }

    @MainActor
    func testNonForcedRefreshIsDebounced() async {
        let store = StacksStore(fetcher: FakeFetcher(result: .success([
            pr(1, head: "a", base: "main"),
        ])))
        await store.refresh(force: true)
        let firstStamp = store.lastRefreshed

        await store.refresh() // within debounce window — skipped
        XCTAssertEqual(store.lastRefreshed, firstStamp)
    }

    @MainActor
    func testAggregateStatusPriority() async {
        func storeWith(_ prs: [PullRequest]) async -> StacksStore {
            let s = StacksStore(fetcher: FakeFetcher(result: .success(prs)))
            await s.refresh(force: true)
            return s
        }

        let failing = await storeWith([
            pr(1, head: "a", base: "main", ci: .failure),
            pr(2, head: "b", base: "main", ci: .pending),
        ])
        XCTAssertEqual(failing.aggregateStatus, .failing)

        let running = await storeWith([
            pr(1, head: "a", base: "main", ci: .pending),
            pr(2, head: "b", base: "main", ci: .success),
        ])
        XCTAssertEqual(running.aggregateStatus, .running)

        let clear = await storeWith([
            pr(1, head: "a", base: "main", ci: .success),
        ])
        XCTAssertEqual(clear.aggregateStatus, .allClear)
    }

    @MainActor
    func testDisplayCapAndHiddenCount() async {
        let many = (1...20).map {
            pr($0, head: "b\($0)", base: "main", updated: TimeInterval($0))
        }
        let store = StacksStore(fetcher: FakeFetcher(result: .success(many)))
        await store.refresh(force: true)

        XCTAssertEqual(store.stacks.count, 20)
        XCTAssertEqual(store.displayedStacks.count, 15)
        XCTAssertEqual(store.hiddenCount, 5)
        // Most recently updated first.
        XCTAssertEqual(store.displayedStacks.first?.name, "b20")
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `swift test 2>&1 | tail -5`
Expected: compile error — `StacksStore` not found.

- [ ] **Step 3: Write `Sources/GraphiteChecker/StacksStore.swift`**

```swift
import Foundation
import Observation

/// Menu bar icon state: worst status across the displayed stacks.
enum AggregateStatus: Equatable {
    case failing
    case running
    case allClear
}

@Observable
@MainActor
final class StacksStore {
    var stacks: [Stack] = []
    var lastRefreshed: Date?
    var errorMessage: String?
    var isRefreshing = false

    let displayCap = 15
    /// Opening the dropdown triggers a refresh; this keeps a double-open
    /// from double-fetching.
    private let debounceInterval: TimeInterval = 5
    private let fetcher: any PRFetching
    private var autoRefreshTask: Task<Void, Never>?

    init(fetcher: any PRFetching = GitHubClient()) {
        self.fetcher = fetcher
    }

    var displayedStacks: [Stack] {
        Array(stacks.prefix(displayCap))
    }

    var hiddenCount: Int {
        max(0, stacks.count - displayCap)
    }

    var aggregateStatus: AggregateStatus {
        var anyRunning = false
        for stack in displayedStacks {
            switch stack.status {
            case .failed: return .failing
            case .running: anyRunning = true
            case .allPassed, .noChecks: break
            }
        }
        return anyRunning ? .running : .allClear
    }

    func refresh(force: Bool = false) async {
        guard !isRefreshing else { return }
        if !force, let last = lastRefreshed,
           Date().timeIntervalSince(last) < debounceInterval {
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let prs = try await fetcher.fetchOpenPRs()
            stacks = StackBuilder.buildStacks(from: prs)
            lastRefreshed = Date()
            errorMessage = nil
        } catch {
            // Keep the last good data; just surface the problem.
            errorMessage = error.localizedDescription
        }
    }

    func startAutoRefresh(interval: TimeInterval = 120) {
        autoRefreshTask?.cancel()
        autoRefreshTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `swift test 2>&1 | tail -5`
Expected: all tests pass.

- [ ] **Step 5: Commit**

```bash
git add Sources/GraphiteChecker/StacksStore.swift Tests/GraphiteCheckerTests/StacksStoreTests.swift
git commit -m "feat: observable stacks store with refresh loop and aggregate status"
```

---

### Task 6: SwiftUI — MenuBarExtra app, stack list, accordion rows

**Files:**
- Delete: `Sources/GraphiteChecker/main.swift`
- Create: `Sources/GraphiteChecker/GraphiteCheckerApp.swift`
- Create: `Sources/GraphiteChecker/Views/StackListView.swift`
- Create: `Sources/GraphiteChecker/Views/StackRowView.swift`

No new unit tests — views are verified manually in Step 5 (the logic they
render is already covered by Tasks 2–5).

- [ ] **Step 1: Delete the placeholder and write the app entry**

```bash
rm Sources/GraphiteChecker/main.swift
```

`Sources/GraphiteChecker/GraphiteCheckerApp.swift`:

```swift
import SwiftUI

@main
struct GraphiteCheckerApp: App {
    @State private var store = StacksStore()

    var body: some Scene {
        MenuBarExtra {
            StackListView(store: store)
        } label: {
            // The label lives in the menu bar permanently, so its .task is
            // the reliable place to kick off the background refresh loop.
            MenuBarIcon(status: store.aggregateStatus)
                .task { store.startAutoRefresh() }
        }
        .menuBarExtraStyle(.window)
    }
}

/// Distinct symbol per status: menu bar items are often rendered as template
/// images, so shape — not just color — must carry the signal.
struct MenuBarIcon: View {
    let status: AggregateStatus

    var body: some View {
        switch status {
        case .failing:
            Image(systemName: "xmark.square.fill")
                .foregroundStyle(.red)
        case .running:
            Image(systemName: "circle.dotted.and.circle")
                .foregroundStyle(.yellow)
        case .allClear:
            Image(systemName: "square.3.layers.3d.top.filled")
        }
    }
}
```

- [ ] **Step 2: Write `Sources/GraphiteChecker/Views/StackListView.swift`**

```swift
import SwiftUI

struct StackListView: View {
    let store: StacksStore
    @State private var showAll = false
    @State private var expanded: Set<Stack.ID> = []

    private var visibleStacks: [Stack] {
        showAll ? store.stacks : store.displayedStacks
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let message = store.errorMessage {
                errorBanner(message)
            }
            if store.stacks.isEmpty && store.errorMessage == nil {
                emptyState
            } else {
                stackList
            }
            Divider()
            footer
        }
        .frame(width: 360)
        .task { await store.refresh() } // refresh on dropdown open (debounced)
    }

    private var header: some View {
        HStack {
            Text("Graphite Stacks")
                .font(.headline)
            Spacer()
            if store.isRefreshing {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
            Text(message)
                .font(.caption)
                .lineLimit(3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(.yellow.opacity(0.12))
    }

    private var emptyState: some View {
        Text(store.lastRefreshed == nil ? "Loading…" : "No open PRs")
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
    }

    private var stackList: some View {
        ScrollView {
            LazyVStack(spacing: 6) {
                ForEach(visibleStacks) { stack in
                    StackRowView(
                        stack: stack,
                        isExpanded: expanded.contains(stack.id),
                        onToggle: {
                            if expanded.contains(stack.id) {
                                expanded.remove(stack.id)
                            } else {
                                expanded.insert(stack.id)
                            }
                        }
                    )
                }
                if !showAll && store.hiddenCount > 0 {
                    Button("Show all (\(store.stacks.count))") {
                        showAll = true
                    }
                    .buttonStyle(.borderless)
                    .padding(.vertical, 4)
                }
            }
            .padding(10)
        }
        .frame(maxHeight: 480)
    }

    private var footer: some View {
        HStack {
            if let last = store.lastRefreshed {
                Text("Updated \(last.formatted(date: .omitted, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                Task { await store.refresh(force: true) }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .help("Refresh now")
            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Image(systemName: "power")
            }
            .buttonStyle(.borderless)
            .help("Quit Graphite Checker")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
```

- [ ] **Step 3: Write `Sources/GraphiteChecker/Views/StackRowView.swift`**

```swift
import SwiftUI

struct StackRowView: View {
    let stack: Stack
    let isExpanded: Bool
    let onToggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            collapsedRow
            if isExpanded {
                // Top of stack first, trunk at the bottom — matches how
                // Graphite draws stacks.
                ForEach(stack.layers.reversed()) { layer in
                    LayerRowView(layer: layer)
                }
                trunkRow
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .quaternarySystemFill))
        )
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2)
                .fill(statusColor)
                .frame(width: 3)
                .padding(.vertical, 4)
        }
    }

    private var collapsedRow: some View {
        Button(action: onToggle) {
            HStack(spacing: 8) {
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(stack.name)
                        .fontWeight(.medium)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("\(stack.repo) · \(stack.layers.count) PR\(stack.layers.count == 1 ? "" : "s")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 12)
                statusLabel
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var statusLabel: some View {
        Text(statusText)
            .font(.caption)
            .foregroundStyle(statusColor)
            .lineLimit(1)
            .truncationMode(.middle)
            .frame(maxWidth: 130, alignment: .trailing)
    }

    private var statusText: String {
        switch stack.status {
        case .allPassed: "✓ all passed"
        case .failed(let branch): "✕ failed @ \(shortBranch(branch))"
        case .running(let branch): "● running @ \(shortBranch(branch))"
        case .noChecks(let branch): "– no checks @ \(shortBranch(branch))"
        }
    }

    private var statusColor: Color {
        switch stack.status {
        case .allPassed: .green
        case .failed: .red
        case .running: .orange
        case .noChecks: .gray
        }
    }

    private func shortBranch(_ branch: String) -> String {
        branch.count > 24 ? "…" + branch.suffix(22) : branch
    }

    private var trunkRow: some View {
        HStack(spacing: 6) {
            Image(systemName: "arrow.turn.down.right")
                .font(.caption2)
            Text(stack.trunk)
            Text("trunk")
                .font(.caption2)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(Capsule().fill(.quaternary))
        }
        .font(.caption)
        .foregroundStyle(.tertiary)
        .padding(.leading, 22)
        .padding(.top, 6)
    }
}

struct LayerRowView: View {
    let layer: StackLayer
    @State private var isHovering = false

    var body: some View {
        Button {
            NSWorkspace.shared.open(layer.pr.url)
        } label: {
            HStack(spacing: 6) {
                ciIcon
                VStack(alignment: .leading, spacing: 1) {
                    Text(layer.pr.headRefName)
                        .font(.callout)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(layer.pr.title)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if layer.pr.isDraft {
                    Text("draft")
                        .font(.caption2)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(.quaternary))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text("#\(layer.pr.number)")
                    .font(.caption)
                    .foregroundStyle(isHovering ? Color.accentColor : .secondary)
                Image(systemName: "arrow.up.right.square")
                    .font(.caption2)
                    .foregroundStyle(isHovering ? Color.accentColor : .secondary)
            }
            .padding(.vertical, 4)
            .padding(.leading, CGFloat(14 + layer.depth * 14))
            .padding(.trailing, 4)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(isHovering ? Color.primary.opacity(0.06) : .clear)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help("Open PR #\(layer.pr.number) on GitHub")
    }

    private var ciIcon: some View {
        Group {
            switch layer.pr.ciStatus {
            case .success:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            case .failure:
                Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
            case .pending:
                Image(systemName: "clock.fill").foregroundStyle(.orange)
            case .none:
                Image(systemName: "minus.circle").foregroundStyle(.gray)
            }
        }
        .font(.caption)
    }
}
```

- [ ] **Step 4: Build and run tests**

Run: `swift build 2>&1 | tail -3 && swift test 2>&1 | tail -3`
Expected: build succeeds, all tests still pass.

- [ ] **Step 5: Manual verification**

Run: `swift run` (leave it running).
Verify in the macOS menu bar:
1. A stacks icon appears; within a few seconds it reflects aggregate CI status.
2. Clicking it opens the dropdown listing up to 15 stacks, most recent first.
3. A multi-PR stack (e.g. `arya/way-2185-add-zoom-controls-to-the-document-viewer`, 2 PRs) shows the bottom-most unpassed layer's status.
4. Clicking the stack expands layers top→trunk; clicking a layer opens the right PR page in the browser.
5. "Show all (N)" reveals the long tail; footer refresh and quit work.

Stop with Ctrl-C when verified.

- [ ] **Step 6: Commit**

```bash
git add -A Sources
git commit -m "feat: MenuBarExtra UI with accordion stack rows"
```

---

### Task 7: App bundle script + README

**Files:**
- Create: `make-app.sh`
- Create: `README.md`

- [ ] **Step 1: Write `make-app.sh`**

```bash
#!/bin/bash
# Assembles "Graphite Checker.app" from a release build.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release

APP="Graphite Checker.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/GraphiteChecker "$APP/Contents/MacOS/"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>GraphiteChecker</string>
  <key>CFBundleIdentifier</key><string>dev.arya.graphite-checker</string>
  <key>CFBundleName</key><string>Graphite Checker</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
EOF

echo "Built: $APP"
echo "Install: mv \"$APP\" /Applications/"
```

- [ ] **Step 2: Make it executable and run it**

Run: `chmod +x make-app.sh && ./make-app.sh`
Expected: `Built: Graphite Checker.app`

- [ ] **Step 3: Launch the bundle to verify LSUIElement behavior**

Run: `open "Graphite Checker.app"`
Verify: icon appears in the menu bar, no Dock icon, dropdown works.
Quit via the dropdown's power button.

- [ ] **Step 4: Write `README.md`**

```markdown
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
swift test    # unit tests (stack building, CI status, store)
swift run     # run the menu bar app from source
```
```

- [ ] **Step 5: Exclude build artifacts from git**

Append to `.gitignore`:

```
Graphite Checker.app/
```

- [ ] **Step 6: Commit**

```bash
git add make-app.sh README.md .gitignore
git commit -m "feat: app bundle script and README"
```

---

### Task 8: Final verification

- [ ] **Step 1: Full test suite**

Run: `swift test 2>&1 | tail -3`
Expected: all tests pass, zero failures.

- [ ] **Step 2: Release build + bundle**

Run: `./make-app.sh`
Expected: clean build, `Built: Graphite Checker.app`.

- [ ] **Step 3: End-to-end check against real data**

Run: `open "Graphite Checker.app"`, then verify against
`gh pr list --author @me` output for one repo that the stacks and statuses
shown match reality. Confirm one known stacked pair (#3465 on #3464 in
`Waypoint-Transit/waypoint-chat`, if still open) renders as a 2-layer stack.

- [ ] **Step 4: Commit any final fixes**

```bash
git add -A && git commit -m "chore: final verification fixes" || echo "nothing to commit"
```
