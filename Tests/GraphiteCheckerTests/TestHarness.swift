// Minimal test harness — this machine has no XCTest/Testing modules
// (Command Line Tools only), so tests are a plain executable.
import Foundation

var testCount = 0
var failureCount = 0

func test(_ name: String, _ body: () throws -> Void) {
    testCount += 1
    do {
        try body()
        print("  ✓ \(name)")
    } catch {
        failureCount += 1
        print("  ✕ \(name) — threw \(error)")
    }
}

func test(_ name: String, _ body: () async throws -> Void) async {
    testCount += 1
    do {
        try await body()
        print("  ✓ \(name)")
    } catch {
        failureCount += 1
        print("  ✕ \(name) — threw \(error)")
    }
}

func expect(
    _ condition: Bool,
    _ message: @autoclosure () -> String = "expected true",
    file: StaticString = #file,
    line: UInt = #line
) {
    if !condition {
        failureCount += 1
        print("    ✕ ASSERT [\(file):\(line)] \(message())")
    }
}

func expectEqual<T: Equatable>(
    _ actual: T,
    _ expected: T,
    file: StaticString = #file,
    line: UInt = #line
) {
    if actual != expected {
        failureCount += 1
        print("    ✕ ASSERT [\(file):\(line)] \(actual) != \(expected)")
    }
}

func suite(_ name: String) {
    print("\n\(name)")
}

func finishAndExit() -> Never {
    print("\n\(testCount) tests, \(failureCount) failures")
    exit(failureCount == 0 ? 0 : 1)
}
