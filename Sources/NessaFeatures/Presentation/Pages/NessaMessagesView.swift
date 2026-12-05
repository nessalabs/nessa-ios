import NessaDesignSystem
import SwiftUI

/// Owns navigation and connection presentation: the home screen with the sidebar under it,
/// and the chats it opens. Screen layouts live in their own views.
public struct NessaMessagesView: View {
  @StateObject private var store: MessagesViewModel
  @StateObject private var linkStore: DesktopLinkViewModel
  @StateObject private var organizationStore: OrganizationSignInViewModel
  private let dependencies: NessaDependencies
  @AppStorage("nessaGatewayAddress") private var address = "ws://127.0.0.1:7420/session"
  @AppStorage("nessaSurfaceInstance") private var instance = ""
  @State private var pairing = false
  @State private var signingIn = false
  /// The last move of the session to its way in, which the next one waits for.
  @State private var entering: Task<Void, Never>?
  /// The sidebar under the home screen is uncovered.
  @State private var sidebar = false
  /// What this phone sent that its chat doesn't show yet, including chats still being made.
  @StateObject private var outgoing = OutgoingMessagesViewModel()
  @StateObject private var homeDictation: DictationViewModel
  private enum Route: Hashable {
    case chat(id: String, focusComposer: Bool)
    /// One channel's chats.
    case channel(NessaChannel)
    /// Every agent at a glance.
    case agents
    /// The person's settings, and the connection page under them.
    case settings
    case connection
    /// The chats archived from Agents.
    case archived
    /// The chats the paired Mac shares, and one of them, read-only.
    case linkedChats
    case linkedChat(String)
    var conversationID: String? {
      if case .chat(let id, _) = self { return id }
      return nil
    }
  }
  @State private var path: [Route] = []
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  public init(dependencies: NessaDependencies) {
    self.dependencies = dependencies
    _store = StateObject(wrappedValue: dependencies.makeMessagesViewModel())
    _linkStore = StateObject(wrappedValue: dependencies.makeDesktopLinkViewModel())
    _organizationStore = StateObject(
      wrappedValue: dependencies.makeOrganizationSignInViewModel())
    _homeDictation = StateObject(wrappedValue: dependencies.makeDictationViewModel())
  }
  public var body: some View {
    // The edge drag opens the sidebar only on the home screen; anywhere deeper it is the
    // system's swipe back.
    NessaSideDrawer(isOpen: $sidebar, edgeDragEnabled: path.isEmpty) {
      NessaSidebar(
        store: store,
        onAgents: { show([.agents]) },
        onChannel: { show([.channel($0)]) },
        onNewChat: compose,
        onSettings: { show([.settings]) })
    } content: {
      stack
    }
    .preferredColorScheme(.dark)
    .tint(MessagesStyle.foreground)
    // Above the stack, not on a screen in it: a screen's tasks run again each time it comes
    // back into view, and connecting again would drop the live connection mid-transition.
    .task {
      if dependencies.mode == .development {
        await store.connect(
          address: "mock://development", credential: "", instance: "development",
          automatically: true)
        return
      }
      if instance.isEmpty { instance = UUID().uuidString.lowercased() }
      if let connection = dependencies.launchConnection {
        await store.connect(
          address: connection.address, credential: connection.credential, instance: instance,
          automatically: true)
        if store.connected { address = connection.address }
        return
      }
      // Both are read, so each card shows what the phone keeps; `WayIn`
      // decides which one the session takes.
      await organizationStore.load()
      await linkStore.load()
      enter()
    }
    // A sign-in, a pairing, or either ending moves the session to the way in
    // the phone now keeps.
    .onChange(of: linkStore.linked?.id) { _, _ in enter() }
    .onChange(of: organizationStore.organization?.origin) { _, _ in enter() }
    .task(id: store.connectionRevision) {
      if store.connected { await store.watchInbox() }
    }
    .task(id: store.connectionRevision) {
      if store.connected { await store.watchReviews() }
    }
    .task(id: scenePhase) {
      guard !Task.isCancelled else { return }
      if scenePhase == .background {
        await store.suspendConnection()
      } else if scenePhase == .active {
        store.resumeConnection()
      }
    }
    .onChange(of: store.deliveryScopeRevision) { _, _ in
      path = []
    }
    // A light tap on every step back, by the back button or the edge swipe: the stack lost
    // its top and kept the rest. The sidebar replacing the stack is not a step back.
    .sensoryFeedback(.impact(weight: .light), trigger: path) { old, new in
      new.count < old.count && Array(old.prefix(new.count)) == new
    }
  }

  private var stack: some View {
    NavigationStack(path: $path) {
      NessaHomeView(
        store: store, desktop: linkStore, organization: organizationStore,
        dictation: homeDictation, outgoing: outgoing,
        onMenu: openSidebar,
        onPair: pair,
        onSignIn: signIn,
        onCompose: compose,
        onStart: { start($0, channel: nil) }
      )
      .navigationDestination(for: Route.self) { route in
        switch route {
        case .chat(let id, let focusComposer):
          NessaThreadView(
            store: store, outgoing: outgoing, conversationID: id,
            dictation: dependencies.makeDictationViewModel(), autoFocusComposer: focusComposer)
        case .agents:
          AgentsView(
            store: store, onOpen: { id in path.append(.chat(id: id, focusComposer: false)) })
        case .channel(let channel):
          ChannelChatsView(
            store: store, channel: channel, dictation: dependencies.makeDictationViewModel(),
            outgoing: outgoing,
            onOpen: { id in path.append(.chat(id: id, focusComposer: false)) },
            // The default channel is no stored channel: a chat made without one lands there.
            onStart: { start($0, channel: channel.isDefault ? nil : channel.channelId) })
        case .settings:
          NessaSettingsView(
            store: store, desktop: linkStore, onConnection: { path.append(.connection) },
            onArchived: { path.append(.archived) })
        case .archived:
          ArchivedChatsView(store: store) { id in
            path.append(.chat(id: id, focusComposer: false))
          }
        case .connection:
          NessaConnectionView(
            store: store, address: $address, instance: instance, desktop: linkStore,
            organization: organizationStore, onPair: pair, onSignIn: signIn,
            onShowChats: { path.append(.linkedChats) })
        case .linkedChats:
          LinkedDesktopChatsView(store: linkStore) { path.append(.linkedChat($0)) }
        case .linkedChat(let id):
          LinkedDesktopThreadView(store: linkStore, conversationID: id)
        }
      }
      .sheet(isPresented: $pairing) {
        PairWithDesktopView(store: linkStore)
          .presentationBackground(MessagesStyle.background)
      }
      .sheet(isPresented: $signingIn) {
        OrganizationSignInView(store: organizationStore)
          .presentationBackground(MessagesStyle.background)
      }
      .alert(
        "Nessa connection",
        isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })
      ) {
        Button("OK") { store.error = nil }
      } message: {
        Text(store.error ?? "")
      }
    }
  }

  /// Moves the session to the way in, one move after another, so a launch
  /// and the changes it reads never connect twice.
  private func enter() {
    let previous = entering
    entering = Task {
      await previous?.value
      await enterNow()
    }
  }

  private func enterNow() async {
    let hosted = dependencies.hostedProducts
    let linked = dependencies.linkedProducts
    let way = WayIn.of(
      organization: hosted == nil ? nil : organizationStore.organization,
      desktop: linked == nil ? nil : linkStore.linked)
    switch way {
    case .organization(let organization):
      guard let hosted, organization.origin != store.hostedOrigin else { return }
      await store.forgetLinked()
      await store.connectHosted(organization, instance: instance, products: hosted)
    case .desktop(let desktop):
      guard let linked, desktop.id != store.linkedDesktopID else { return }
      await store.forgetLinked()
      await store.connectLinked(desktop, instance: instance, products: linked)
    case .saved:
      await store.forgetLinked()
      guard !store.connected else { return }
      await store.connect(
        address: address, credential: "", instance: instance,
        restoringSavedProfile: true, automatically: true)
    }
  }

  private func signIn() {
    organizationStore.reset()
    signingIn = true
  }

  private func pair() {
    linkStore.reset()
    pairing = true
  }

  private func openSidebar() {
    withAnimation(reduceMotion ? nil : NessaDrawerStyle.motion) { sidebar = true }
  }

  private func closeSidebar() {
    withAnimation(reduceMotion ? nil : NessaDrawerStyle.motion) { sidebar = false }
  }

  /// Opens what the sidebar picked in place of whatever was open, as the sidebar closes.
  private func show(_ routes: [Route]) {
    path = routes
    closeSidebar()
  }

  /// Opens a new chat with `first` already in it, while the chat is made and the message sent
  /// behind it: a slow or failed send shows in the chat, never in the composer it left.
  private func start(_ first: HomeFirstMessage, channel: String?) {
    let id = outgoing.start(first, channel: channel, store: store)
    path.append(.chat(id: id, focusComposer: false))
  }

  /// A new, empty chat, opened with its composer ready.
  private func compose() {
    Task {
      if let id = await store.create() {
        show([.chat(id: id, focusComposer: true)])
      }
    }
  }
}
