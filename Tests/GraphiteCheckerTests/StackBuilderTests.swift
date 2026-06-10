import Foundation
import GraphiteCheckerCore

func runStackBuilderTests() {
    suite("StackBuilder topology")

    test("linear chain") {
        let stacks = StackBuilder.buildStacks(from: [
            pr(3, head: "c", base: "b"),
            pr(1, head: "a", base: "main"),
            pr(2, head: "b", base: "a"),
        ])
        expectEqual(stacks.count, 1)
        let s = stacks[0]
        expectEqual(s.name, "a")
        expectEqual(s.trunk, "main")
        expectEqual(s.layers.map(\.pr.number), [1, 2, 3])
        expectEqual(s.layers.map(\.depth), [0, 1, 2])
    }

    test("standalone PR is a one-layer stack") {
        let stacks = StackBuilder.buildStacks(from: [pr(7, head: "solo", base: "develop")])
        expectEqual(stacks.count, 1)
        expectEqual(stacks[0].layers.count, 1)
        expectEqual(stacks[0].name, "solo")
        expectEqual(stacks[0].trunk, "develop")
    }

    test("same branch names in different repos are separate stacks") {
        let stacks = StackBuilder.buildStacks(from: [
            pr(1, head: "a", base: "main", repo: "acme/app"),
            pr(2, head: "b", base: "a", repo: "acme/app"),
            pr(3, head: "a", base: "main", repo: "acme/other"),
        ])
        expectEqual(stacks.count, 2)
        let app = stacks.first { $0.repo == "acme/app" }
        let other = stacks.first { $0.repo == "acme/other" }
        expectEqual(app?.layers.count, 2)
        expectEqual(other?.layers.count, 1)
    }

    test("forked stack: depth-first, siblings after parent ordered by number") {
        let stacks = StackBuilder.buildStacks(from: [
            pr(1, head: "a", base: "main"),
            pr(3, head: "c", base: "a"),
            pr(2, head: "b", base: "a"),
        ])
        expectEqual(stacks.count, 1)
        let s = stacks[0]
        expectEqual(s.layers.map(\.pr.number), [1, 2, 3])
        expectEqual(s.layers.map(\.depth), [0, 1, 1])
    }

    test("every PR appears exactly once even with a base<->head cycle") {
        let stacks = StackBuilder.buildStacks(from: [
            pr(1, head: "x", base: "y"),
            pr(2, head: "y", base: "x"),
        ])
        let allNumbers = stacks.flatMap { $0.layers.map(\.pr.number) }.sorted()
        expectEqual(allNumbers, [1, 2])
    }

    test("stacks sorted by most recent activity across layers") {
        let stacks = StackBuilder.buildStacks(from: [
            pr(1, head: "old", base: "main", updated: 100),
            pr(2, head: "fresh", base: "main", updated: 900),
            pr(3, head: "mid", base: "fresh", updated: 200),
        ])
        expectEqual(stacks.map(\.name), ["fresh", "old"])
        expectEqual(stacks[0].lastUpdated, Date(timeIntervalSince1970: 900))
    }
}
