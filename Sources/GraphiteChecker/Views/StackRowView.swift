import SwiftUI
import GraphiteCheckerCore

struct StackRowView: View {
    let stack: Stack
    let isExpanded: Bool
    let onToggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            collapsedRow
            if isExpanded {
                // Top of stack first, trunk at the bottom — matches how
                // Graphite draws stacks.
                ForEach(stack.layers.reversed()) { layer in
                    LayerRowView(layer: layer)
                }
                trunkRow
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .quaternarySystemFill))
        )
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2)
                .fill(statusColor)
                .frame(width: 3)
                .padding(.vertical, 4)
        }
    }

    private var collapsedRow: some View {
        HStack(spacing: 8) {
            Button(action: onToggle) {
                HStack(spacing: 8) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(stack.displayTitle)
                            .fontWeight(.medium)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text("\(stack.repo) · \(stack.layers.count) PR\(stack.layers.count == 1 ? "" : "s")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 12)
                    statusLabel
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            graphiteButton
        }
    }

    @ViewBuilder
    private var graphiteButton: some View {
        if let url = stack.graphiteURL {
            Button {
                NSWorkspace.shared.open(url)
            } label: {
                Image(systemName: "square.stack.3d.up.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Open stack in Graphite")
        }
    }

    private var statusLabel: some View {
        Text(statusText)
            .font(.caption)
            .foregroundStyle(statusColor)
            .lineLimit(1)
            .truncationMode(.middle)
            .frame(maxWidth: 170, alignment: .trailing)
    }

    private var statusText: String {
        switch stack.status {
        case .allPassed: "✓ all passed"
        case .failed(let branch): "✕ failed @ \(shortBranch(branch))"
        case .running(let branch): "● running @ \(shortBranch(branch))"
        case .noChecks(let branch): "– no checks @ \(shortBranch(branch))"
        }
    }

    private var statusColor: Color {
        switch stack.status {
        case .allPassed: .green
        case .failed: .red
        case .running: .orange
        case .noChecks: .gray
        }
    }

    private func shortBranch(_ branch: String) -> String {
        branch.count > 24 ? "…" + branch.suffix(22) : branch
    }

    private var trunkRow: some View {
        HStack(spacing: 6) {
            Image(systemName: "arrow.turn.down.right")
                .font(.caption2)
            Text(stack.trunk)
            Text("trunk")
                .font(.caption2)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(Capsule().fill(.quaternary))
        }
        .font(.caption)
        .foregroundStyle(.tertiary)
        .padding(.leading, 22)
        .padding(.top, 6)
    }
}

struct LayerRowView: View {
    let layer: StackLayer
    @State private var isHovering = false

    var body: some View {
        Button {
            NSWorkspace.shared.open(layer.pr.url)
        } label: {
            HStack(spacing: 6) {
                ciIcon
                VStack(alignment: .leading, spacing: 1) {
                    Text(layer.pr.headRefName)
                        .font(.callout)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(layer.pr.title)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if layer.pr.isDraft {
                    Text("draft")
                        .font(.caption2)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(.quaternary))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text("#\(layer.pr.number)")
                    .font(.caption)
                    .foregroundStyle(isHovering ? Color.accentColor : .secondary)
                Image(systemName: "arrow.up.right.square")
                    .font(.caption2)
                    .foregroundStyle(isHovering ? Color.accentColor : .secondary)
            }
            .padding(.vertical, 4)
            .padding(.leading, CGFloat(14 + layer.depth * 14))
            .padding(.trailing, 4)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(isHovering ? Color.primary.opacity(0.06) : .clear)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help("Open PR #\(layer.pr.number) on GitHub")
    }

    private var ciIcon: some View {
        Group {
            switch layer.pr.ciStatus {
            case .success:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            case .failure:
                Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
            case .pending:
                Image(systemName: "clock.fill").foregroundStyle(.orange)
            case .none:
                Image(systemName: "minus.circle").foregroundStyle(.gray)
            }
        }
        .font(.caption)
    }
}
