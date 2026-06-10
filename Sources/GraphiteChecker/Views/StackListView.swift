import SwiftUI
import GraphiteCheckerCore

struct StackListView: View {
    let store: StacksStore
    @State private var showAll = false
    @State private var expanded: Set<Stack.ID> = []

    private var visibleStacks: [Stack] {
        showAll ? store.stacks : store.displayedStacks
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let message = store.errorMessage {
                errorBanner(message)
            }
            if store.stacks.isEmpty && store.errorMessage == nil {
                emptyState
            } else {
                stackList
            }
            Divider()
            footer
        }
        .frame(width: 360)
        .task { await store.refresh() } // refresh on dropdown open (debounced)
    }

    private var header: some View {
        HStack {
            Text("Graphite Stacks")
                .font(.headline)
            Spacer()
            if store.isRefreshing {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
            Text(message)
                .font(.caption)
                .lineLimit(3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(.yellow.opacity(0.12))
    }

    private var emptyState: some View {
        Text(store.lastRefreshed == nil ? "Loading…" : "No open PRs")
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
    }

    private var stackList: some View {
        ScrollView {
            LazyVStack(spacing: 6) {
                ForEach(visibleStacks) { stack in
                    StackRowView(
                        stack: stack,
                        isExpanded: expanded.contains(stack.id),
                        onToggle: {
                            if expanded.contains(stack.id) {
                                expanded.remove(stack.id)
                            } else {
                                expanded.insert(stack.id)
                            }
                        }
                    )
                }
                if !showAll && store.hiddenCount > 0 {
                    Button("Show all (\(store.stacks.count))") {
                        showAll = true
                    }
                    .buttonStyle(.borderless)
                    .padding(.vertical, 4)
                }
            }
            .padding(10)
        }
        .frame(maxHeight: 480)
    }

    private var footer: some View {
        HStack {
            if let last = store.lastRefreshed {
                Text("Updated \(last.formatted(date: .omitted, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                Task { await store.refresh(force: true) }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .help("Refresh now")
            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Image(systemName: "power")
            }
            .buttonStyle(.borderless)
            .help("Quit Graphite Checker")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
