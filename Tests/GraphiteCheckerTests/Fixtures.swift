import Foundation
import GraphiteCheckerCore

// Shared fixture builders used across test suites.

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
