import Foundation
import Observation

/// Menu bar icon state: worst status across the displayed stacks.
public enum AggregateStatus: Equatable, Sendable {
    case failing
    case running
    case allClear
}

@Observable
@MainActor
public final class StacksStore {
    public var stacks: [Stack] = []
    public var lastRefreshed: Date?
    public var errorMessage: String?
    public var isRefreshing = false

    public let displayCap = 15
    /// Opening the dropdown triggers a refresh; this keeps a double-open
    /// from double-fetching.
    private let debounceInterval: TimeInterval = 5
    private let fetcher: any PRFetching
    private var autoRefreshTask: Task<Void, Never>?

    public init(fetcher: any PRFetching = GitHubClient()) {
        self.fetcher = fetcher
    }

    public var displayedStacks: [Stack] {
        Array(stacks.prefix(displayCap))
    }

    public var hiddenCount: Int {
        max(0, stacks.count - displayCap)
    }

    public var aggregateStatus: AggregateStatus {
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

    public func refresh(force: Bool = false) async {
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

    public func startAutoRefresh(interval: TimeInterval = 120) {
        autoRefreshTask?.cancel()
        autoRefreshTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }
}
