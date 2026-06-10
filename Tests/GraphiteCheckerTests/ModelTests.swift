import Foundation
import GraphiteCheckerCore

func runModelTests() {
    suite("CIStatus mapping")

    test("maps rollup states") {
        expectEqual(CIStatus(rollupState: "SUCCESS"), .success)
        expectEqual(CIStatus(rollupState: "FAILURE"), .failure)
        expectEqual(CIStatus(rollupState: "ERROR"), .failure)
        expectEqual(CIStatus(rollupState: "PENDING"), .pending)
        expectEqual(CIStatus(rollupState: "EXPECTED"), .pending)
        expectEqual(CIStatus(rollupState: nil), CIStatus.none)
        expectEqual(CIStatus(rollupState: "SOMETHING_NEW"), CIStatus.none)
    }

    suite("Stack.status — bottom-most unpassed layer")

    test("all layers passed is allPassed") {
        let s = stack(layers: [
            pr(1, head: "a", base: "main", ci: .success),
            pr(2, head: "b", base: "a", ci: .success),
        ])
        expectEqual(s.status, .allPassed)
    }

    test("bottom failure wins over higher pending") {
        let s = stack(layers: [
            pr(1, head: "a", base: "main", ci: .failure),
            pr(2, head: "b", base: "a", ci: .pending),
        ])
        expectEqual(s.status, .failed(branch: "a"))
    }

    test("first unpassed above green bottom") {
        let s = stack(layers: [
            pr(1, head: "a", base: "main", ci: .success),
            pr(2, head: "b", base: "a", ci: .failure),
            pr(3, head: "c", base: "b", ci: .pending),
        ])
        expectEqual(s.status, .failed(branch: "b"))
    }

    test("pending reported as running") {
        let s = stack(layers: [
            pr(1, head: "a", base: "main", ci: .success),
            pr(2, head: "b", base: "a", ci: .pending),
        ])
        expectEqual(s.status, .running(branch: "b"))
    }

    test("no checks reported") {
        let s = stack(layers: [
            pr(1, head: "a", base: "main", ci: CIStatus.none),
            pr(2, head: "b", base: "a", ci: .success),
        ])
        expectEqual(s.status, .noChecks(branch: "a"))
    }

    test("graphiteURL points at the root PR's Graphite page") {
        let s = stack(layers: [
            pr(3137, head: "a", base: "main", repo: "Waypoint-Transit/waypoint-chat"),
            pr(3180, head: "b", base: "a", repo: "Waypoint-Transit/waypoint-chat"),
        ])
        expectEqual(
            s.graphiteURL,
            URL(string: "https://app.graphite.com/github/pr/Waypoint-Transit/waypoint-chat/3137")
        )
    }

    test("lastUpdated is max across layers") {
        let s = stack(layers: [
            pr(1, head: "a", base: "main", updated: 100),
            pr(2, head: "b", base: "a", updated: 500),
        ])
        expectEqual(s.lastUpdated, Date(timeIntervalSince1970: 500))
    }
}
