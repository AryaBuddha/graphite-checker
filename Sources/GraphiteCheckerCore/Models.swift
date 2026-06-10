import Foundation

/// CI state of a single PR, mapped from GraphQL `statusCheckRollup.state`.
public enum CIStatus: Equatable, Sendable {
    case success
    case failure
    case pending
    case none

    public init(rollupState: String?) {
        switch rollupState {
        case "SUCCESS": self = .success
        case "FAILURE", "ERROR": self = .failure
        case "PENDING", "EXPECTED": self = .pending
        default: self = .none
        }
    }
}

public struct PullRequest: Equatable, Identifiable, Sendable {
    public let number: Int
    public let title: String
    public let isDraft: Bool
    public let headRefName: String
    public let baseRefName: String
    public let repo: String
    public let url: URL
    public let updatedAt: Date
    public let ciStatus: CIStatus

    public var id: String { "\(repo)#\(number)" }

    public init(
        number: Int,
        title: String,
        isDraft: Bool,
        headRefName: String,
        baseRefName: String,
        repo: String,
        url: URL,
        updatedAt: Date,
        ciStatus: CIStatus
    ) {
        self.number = number
        self.title = title
        self.isDraft = isDraft
        self.headRefName = headRefName
        self.baseRefName = baseRefName
        self.repo = repo
        self.url = url
        self.updatedAt = updatedAt
        self.ciStatus = ciStatus
    }
}

public struct StackLayer: Equatable, Identifiable, Sendable {
    public let pr: PullRequest
    public let depth: Int

    public var id: String { pr.id }

    public init(pr: PullRequest, depth: Int) {
        self.pr = pr
        self.depth = depth
    }
}

/// Status shown on a collapsed stack row: the bottom-most unpassed layer.
public enum StackStatus: Equatable, Sendable {
    case allPassed
    case failed(branch: String)
    case running(branch: String)
    case noChecks(branch: String)
}

public struct Stack: Equatable, Identifiable, Sendable {
    public let repo: String
    /// Root PR's head branch — the stack's display name.
    public let name: String
    /// Root PR's base branch (trunk), shown grayed at the bottom when expanded.
    public let trunk: String
    /// Depth-first from the root: layers[0] is the bottom of the stack.
    public let layers: [StackLayer]

    public var id: String { "\(repo)/\(name)" }

    public init(repo: String, name: String, trunk: String, layers: [StackLayer]) {
        self.repo = repo
        self.name = name
        self.trunk = trunk
        self.layers = layers
    }

    public var lastUpdated: Date {
        layers.map(\.pr.updatedAt).max() ?? .distantPast
    }

    /// Ticket ID (e.g. "WAY-2185") pulled from the root PR's title or branch;
    /// falls back to the root branch name for untracked work.
    public var displayTitle: String {
        guard let root = layers.first?.pr else { return name }
        for source in [root.title, root.headRefName] {
            if let range = source.range(
                of: #"[A-Za-z]{2,}-\d+"#,
                options: .regularExpression
            ) {
                return source[range].uppercased()
            }
        }
        return name
    }

    /// The stack's page in the Graphite web app (any PR's page shows the
    /// whole stack; use the root's).
    public var graphiteURL: URL? {
        guard let root = layers.first else { return nil }
        return URL(string: "https://app.graphite.com/github/pr/\(repo)/\(root.pr.number)")
    }

    /// Walk from the bottom up; report the first layer that hasn't passed.
    public var status: StackStatus {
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
