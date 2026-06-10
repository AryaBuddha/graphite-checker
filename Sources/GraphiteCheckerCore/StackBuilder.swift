import Foundation

public enum StackBuilder {
    /// Rebuild Graphite stacks from open-PR branch topology.
    /// Within a repo, PR B sits on PR A when B.baseRefName == A.headRefName.
    /// Invariant: every input PR appears in exactly one stack, exactly once.
    public static func buildStacks(from prs: [PullRequest]) -> [Stack] {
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
