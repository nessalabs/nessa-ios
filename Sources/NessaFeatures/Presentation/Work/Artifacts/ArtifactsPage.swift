import NessaDesignSystem
import SwiftUI

/// What a project’s chats made, as pictures, newest first; two words above choose the type and
/// the order.
struct ArtifactsPage: View {
  let context: ProjectPageContext
  @State private var model = ArtifactsModel()
  @State private var wanted = ArtifactFilter()
  @State private var searching = false
  @FocusState private var typing: Bool
  @Environment(\.workColumn) private var column
  @Environment(\.dynamicTypeSize) private var textSize
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// What the list is read again for.
  private struct Cause: Hashable {
    let active: Bool
    let filter: ArtifactFilter
    let connection: Int
  }

  private var port: (any ArtifactsGateway)? { context.place.work.artifacts }
  private var project: String { context.project.channelId }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        if searching { search }
        if !model.kinds.isEmpty || wanted.narrows { choices }
        found
      }
      .padding(.horizontal, WorkStyle.horizontal)
      .padding(.bottom, NessaSpacing.xl)
    }
    .scrollDismissesKeyboard(.interactively)
    .refreshable { await model.read(wanted, from: port, in: project) }
    .messagesScrollEdges()
    .overlay {
      if model.items.value == nil {
        LoadedView(state: model.items, retry: { Task { await read() } }) { _ in EmptyView() }
      }
    }
    .toolbar {
      if context.active {
        ToolbarItem(placement: .automatic) {
          Button(action: toggleSearch) {
            NessaIcon(.search, size: MessagesStyle.rowIcon)
              .foregroundStyle(searching ? NessaColor.accentInk : WorkStyle.ink)
          }
          .buttonStyle(.nessaPress)
          .accessibilityLabel(searching ? "Close search" : "Search artifacts")
        }
      }
    }
    .task(
      id: Cause(
        active: context.active, filter: wanted,
        connection: context.place.store.connectionRevision)
    ) {
      guard context.active else { return }
      // While words are typed only the last ones are asked for.
      if wanted.query != model.filter.query {
        try? await Task.sleep(for: .milliseconds(250))
        if Task.isCancelled { return }
      }
      await read()
    }
  }

  private func read() async { await model.read(wanted, from: port, in: project) }

  private func toggleSearch() {
    withAnimation(reduceMotion ? nil : NessaMotion.standard()) {
      searching.toggle()
      if !searching { wanted.words = "" }
    }
  }

  private var search: some View {
    HStack(spacing: NessaSpacing.xs) {
      NessaIcon(.search, size: MessagesStyle.rowIcon).foregroundStyle(WorkStyle.quietInk)
      TextField("Search artifacts", text: $wanted.words)
        .font(WorkStyle.body)
        .foregroundStyle(WorkStyle.ink)
        .focused($typing)
        .onAppear { typing = true }
        .submitLabel(.search)
        .autocorrectionDisabled()
    }
    .padding(.horizontal, NessaSpacing.sm)
    .frame(minHeight: WorkStyle.fieldHeight)
    .background(
      WorkStyle.fieldFill,
      in: RoundedRectangle(cornerRadius: WorkStyle.fieldRadius, style: .continuous)
    )
    .padding(.top, NessaSpacing.xs)
  }

  private var choices: some View {
    // Side by side while both fit, under each other at the largest text sizes.
    ViewThatFits(in: .horizontal) {
      HStack(spacing: ArtifactsStyle.choiceGap) { menus }
      VStack(alignment: .leading, spacing: 0) { menus }
    }
    .padding(.horizontal, NessaSpacing.xxs)
  }

  @ViewBuilder private var menus: some View {
    ArtifactChoice(title: wanted.kind.map(ArtifactCopy.name) ?? "All types", label: "Type") {
      Picker("Type", selection: $wanted.kind) {
        Text("All types").tag(LibraryArtifact.Kind?.none)
        ForEach(LibraryArtifact.Kind.allCases.filter(offered), id: \.self) { kind in
          Text(ArtifactCopy.name(kind)).tag(LibraryArtifact.Kind?.some(kind))
        }
      }
    }
    ArtifactChoice(title: ArtifactCopy.name(wanted.sort), label: "Order") {
      Picker("Order", selection: $wanted.sort) {
        ForEach(ArtifactSort.allCases, id: \.self) { Text(ArtifactCopy.name($0)).tag($0) }
      }
    }
  }
  private func offered(_ kind: LibraryArtifact.Kind) -> Bool {
    model.kinds.contains(kind) || kind == wanted.kind
  }

  @ViewBuilder private var found: some View {
    if let items = model.items.value {
      if items.isEmpty {
        WorkNotice(model.filter.narrows ? "Nothing found" : "No artifacts yet")
          .padding(.top, NessaSpacing.xl * 3)
      } else {
        LazyVGrid(columns: columns, spacing: ArtifactsStyle.rowGap) {
          ForEach(items) { item in
            let place = ProjectPlace.artifact(item.id, chat: item.chat)
            Button { context.place.open(place) } label: {
              ArtifactTile(
                artifact: item, port: port, height: height,
                chosen: context.place.shown == place)
            }
            .buttonStyle(.nessaPress)
            .onAppear { if item.id == items.last?.id { readMore() } }
          }
        }
        .padding(.top, NessaSpacing.xs)
        if model.stuck {
          Button("Load more", action: readMore)
            .font(WorkStyle.rowTitle)
            .foregroundStyle(WorkStyle.ink)
            .buttonStyle(.nessaPress)
            .frame(maxWidth: .infinity, minHeight: WorkStyle.fieldHeight)
            .padding(.top, NessaSpacing.sm)
        }
      }
    }
  }

  private func readMore() { Task { await model.readMore(from: port, in: project) } }

  private var columns: [GridItem] {
    Array(
      repeating: GridItem(.flexible(), spacing: ArtifactsStyle.columnGap, alignment: .top),
      count: textSize.isAccessibilitySize ? 1 : 2)
  }
  private var height: CGFloat {
    if textSize.isAccessibilitySize { return ArtifactsStyle.widePicture }
    return column == .list ? ArtifactsStyle.smallPicture : ArtifactsStyle.picture
  }
}

/// A word that opens a menu to choose another.
private struct ArtifactChoice<Options: View>: View {
  let title: String
  let label: String
  @ViewBuilder let options: Options

  var body: some View {
    Menu {
      options
    } label: {
      HStack(spacing: NessaSpacing.xxs) {
        Text(title).font(ArtifactsStyle.choice).lineLimit(1)
        NessaIcon(.chevronDown, size: ArtifactsStyle.choiceMark)
      }
      .foregroundStyle(WorkStyle.quietInk)
      .frame(minHeight: WorkStyle.tabHeight)
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
    .accessibilityLabel(label)
    .accessibilityValue(title)
  }
}
