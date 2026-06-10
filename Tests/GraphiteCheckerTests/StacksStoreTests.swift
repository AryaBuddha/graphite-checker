import Foundation
import GraphiteCheckerCore

private struct FakeFetcher: PRFetching {
    var result: Result<[PullRequest], GitHubClientError>
    func fetchOpenPRs() async throws -> [PullRequest] {
        try result.get()
    }
}

@MainActor
func runStacksStoreTests() async {
    suite("StacksStore")

    await test("refresh success populates stacks and clears error") {
        let store = StacksStore(fetcher: FakeFetcher(result: .success([
            pr(1, head: "a", base: "main", ci: .failure),
            pr(2, head: "b", base: "a", ci: .pending),
        ])))
        store.errorMessage = "stale error"

        await store.refresh(force: true)

        expectEqual(store.stacks.count, 1)
        expectEqual(store.errorMessage, nil)
        expect(store.lastRefreshed != nil, "lastRefreshed should be set")
    }

    await test("refresh failure keeps last good data and sets error") {
        let failing = StacksStore(fetcher: FakeFetcher(
            result: .failure(GitHubClientError(message: "not authenticated"))
        ))
        failing.stacks = StackBuilder.buildStacks(from: [pr(1, head: "a", base: "main")])

        await failing.refresh(force: true)

        expectEqual(failing.stacks.count, 1) // never blanked on failure
        expectEqual(failing.errorMessage, "not authenticated")
    }

    await test("non-forced refresh is debounced") {
        let store = StacksStore(fetcher: FakeFetcher(result: .success([
            pr(1, head: "a", base: "main"),
        ])))
        await store.refresh(force: true)
        let firstStamp = store.lastRefreshed

        await store.refresh() // within debounce window — skipped
        expectEqual(store.lastRefreshed, firstStamp)
    }

    await test("aggregate status priority: failing > running > allClear") {
        @MainActor
        func storeWith(_ prs: [PullRequest]) async -> StacksStore {
            let s = StacksStore(fetcher: FakeFetcher(result: .success(prs)))
            await s.refresh(force: true)
            return s
        }

        let failing = await storeWith([
            pr(1, head: "a", base: "main", ci: .failure),
            pr(2, head: "b", base: "main", ci: .pending),
        ])
        expectEqual(failing.aggregateStatus, .failing)

        let running = await storeWith([
            pr(1, head: "a", base: "main", ci: .pending),
            pr(2, head: "b", base: "main", ci: .success),
        ])
        expectEqual(running.aggregateStatus, .running)

        let clear = await storeWith([
            pr(1, head: "a", base: "main", ci: .success),
        ])
        expectEqual(clear.aggregateStatus, .allClear)
    }

    await test("display cap and hidden count") {
        let many = (1...20).map {
            pr($0, head: "b\($0)", base: "main", updated: TimeInterval($0))
        }
        let store = StacksStore(fetcher: FakeFetcher(result: .success(many)))
        await store.refresh(force: true)

        expectEqual(store.stacks.count, 20)
        expectEqual(store.displayedStacks.count, 15)
        expectEqual(store.hiddenCount, 5)
        expectEqual(store.displayedStacks.first?.name, "b20") // most recent first
    }
}
