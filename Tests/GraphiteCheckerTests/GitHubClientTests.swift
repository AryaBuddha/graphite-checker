import Foundation
import GraphiteCheckerCore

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

func runGitHubClientTests() {
    suite("GitHubClient decoding")

    test("decodePages flattens pages and maps fields") {
        let prs = try GitHubClient.decodePages(Data(fixture.utf8))
        expectEqual(prs.count, 2)

        expectEqual(prs[0].number, 3464)
        expectEqual(prs[0].repo, "acme/app")
        expectEqual(prs[0].headRefName, "arya/zoom")
        expectEqual(prs[0].baseRefName, "develop")
        expectEqual(prs[0].ciStatus, .failure)
        expectEqual(prs[0].isDraft, false)

        expectEqual(prs[1].number, 3465)
        expectEqual(prs[1].ciStatus, CIStatus.none) // null rollup = no checks
        expectEqual(prs[1].isDraft, true)
        expectEqual(prs[1].url, URL(string: "https://github.com/acme/app/pull/3465")!)
    }
}
