import Foundation

public protocol PRFetching: Sendable {
    func fetchOpenPRs() async throws -> [PullRequest]
}

public struct GitHubClientError: LocalizedError, Sendable {
    public let message: String
    public var errorDescription: String? { message }

    public init(message: String) {
        self.message = message
    }
}

public struct GitHubClient: PRFetching {
    public init() {}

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
    public static func locateGH() -> String? {
        let candidates = [
            "/opt/homebrew/bin/gh",
            "/usr/local/bin/gh",
            "/usr/bin/gh",
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    public func fetchOpenPRs() async throws -> [PullRequest] {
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

    public static func decodePages(_ data: Data) throws -> [PullRequest] {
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
                                ? message!
                                : "gh exited with status \(process.terminationStatus)"
                        ))
                    }
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
