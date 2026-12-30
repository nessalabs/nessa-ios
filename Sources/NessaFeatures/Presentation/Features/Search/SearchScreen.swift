import NessaDesignSystem
import SwiftUI

/// Search screen across chats, projects, and computers.
///
/// Pure drawing view: takes a query binding, ``SearchValues``, and ``SearchActions``.
struct SearchScreen: View {
  @Environment(\.nessaMetrics) private var metrics

  @Binding var query: String
  let values: SearchValues
  let actions: SearchActions

  var body: some View {
    NessaSheetFrame(title: "Search", onClose: actions.close) {
      VStack(spacing: NessaSpacing.sm) {
        NessaField(
          "Search chats",
          text: $query,
          leadingIcon: .search,
          clearAccessibilityLabel: "Clear search"
        )
        .padding(.horizontal, metrics.pageMargin)

        if values.results.isEmpty {
          NessaEmptyPlace(
            icon: .search,
            title: query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              ? "No chats yet"
              : "No matching chats",
            subtitle: query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              ? "Your recent chats across projects will appear here."
              : "Try searching by chat title, project name, or agent."
          )
        } else {
          ScrollView {
            LazyVStack(spacing: NessaSpacing.rowGap) {
              ForEach(values.results) { item in
                Button {
                  actions.openChat(item.id)
                } label: {
                  NessaListRow(
                    title: item.title,
                    detail: item.detailLine.isEmpty ? nil : item.detailLine
                  ) {
                    NessaAgentAvatar(
                      agent: item.agent,
                      progress: item.state.progressMode,
                      badge: item.state.badge
                    )
                  } trailing: {
                    NessaCountLabel(item.age)
                  }
                }
                .buttonStyle(.nessaPress)
              }
            }
            .padding(.horizontal, metrics.pageMargin)
            .padding(.bottom, NessaSpacing.xl)
          }
        }
      }
      .padding(.top, NessaSpacing.xs)
    }
  }
}

// MARK: - Previews

#if DEBUG
private struct SearchScreenPreviewHost: View {
  @State private var query: String
  private let items: [SearchChatItem]

  init(query: String, items: [SearchChatItem]) {
    _query = State(initialValue: query)
    self.items = items
  }

  var body: some View {
    SearchScreen(
      query: $query,
      values: SearchValues(query: query, results: SearchValues.filter(items, query: query)),
      actions: SearchActions(close: {})
    )
  }
}

private enum SearchPreviewFixtures {
  static let gateway = GatewayID.standIn("preview")
  static let items: [SearchChatItem] = [
    SearchChatItem(
      id: GatewayItemID(gateway: gateway, raw: "s-1"),
      title: "Refactor design tokens",
      preview: "Updated Colors.swift for dark and light modes",
      projectName: "nessa-ios",
      computerLabel: "MacBook Pro",
      age: "3m",
      agent: "claude",
      state: .working(done: 3, total: 5)
    ),
    SearchChatItem(
      id: GatewayItemID(gateway: gateway, raw: "s-2"),
      title: "Fix gateway reconnect",
      preview: "Added exponential backoff on timeout",
      projectName: "nessa-agent",
      age: "1h",
      agent: "codex",
      state: .done
    ),
  ]
}

#Preview("Search — Results (Dark)") {
  SearchScreenPreviewHost(query: "token", items: SearchPreviewFixtures.items)
    .preferredColorScheme(.dark)
}

#Preview("Search — Empty (Light)") {
  SearchScreenPreviewHost(query: "nonexistent", items: SearchPreviewFixtures.items)
    .preferredColorScheme(.light)
}
#endif
