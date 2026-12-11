import NessaDesignSystem
import SwiftUI

/// Owns navigation and connection presentation: the home screen with the sidebar under it,
/// and the chats it opens. Screen layouts live in their own views.
public struct NessaMessagesView: View {
  @State private var gateways: GatewaysViewModel
  @State private var linkStore: DesktopLinkViewModel
  @State private var cloudStore: NessaCloudViewModel
  @State private var organizationStore: OrganizationSignInViewModel
  private let dependencies: NessaDependencies
  private var store: MessagesViewModel { gateways.current }
  private var tasksStore: TasksViewModel { gateways.currentTasks }
  @AppStorage("nessaGatewayAddress") private var address = "ws://127.0.0.1:7420/session"
  @AppStorage("nessaSurfaceInstance") private var instance = ""
  @State private var pairing = false
  /// A Mac picked in Devices, which the pairing sheet connects to at once.
  @State private var pairingMac: CloudMac?
  /// The pairing sheet asked for the organization's sign-in, opened once it has closed.
  @State private var organizationNext = false
  @State private var signingIn = false
  /// Launch has read the organization and the paired Mac, so a way in can be chosen.
  @State private var loaded = false
  /// This run connects where launch was told to, and Connect goes back there.
  @State private var fixed = false
  /// The sidebar under the home screen is uncovered.
  @State private var sidebar = false
  /// What this phone sent that its chat doesn't show yet, including chats still being made.
  @State private var outgoing = OutgoingMessagesViewModel()
  @State private var homeDictation: DictationViewModel
  private enum Route: Hashable {
    case chat(id: String, focusComposer: Bool)
    /// One project: its coordinator chat.
    case channel(NessaChannel)
    /// Every thread in one project.
    case projectThreads(NessaChannel)
    /// Pending decisions waiting on the person.
    case decisions
    /// The decision pager opened on one decision, its queue limited to `project` when set.
    case decision(id: String, project: String?)
    /// Every agent at a glance.
    case agents
    /// Tasks: every project's, or one project's.
    case tasks(project: String?)
    case task(String)
    /// The person's settings, and the pages under them.
    case settings
    case account
    case organization
    case devices
    case macDetail(UUID)
    case about
    /// The chats archived from Agents.
    case archived
    /// The chats an approved Mac shares, and one of them, read-only.
    case linkedChats(UUID)
    case linkedChat(UUID, String)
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
    _gateways = State(initialValue: dependencies.makeGatewaysViewModel())
    let linkStore = dependencies.makeDesktopLinkViewModel()
    _linkStore = State(initialValue: linkStore)
    _cloudStore = State(initialValue: dependencies.makeNessaCloudViewModel(link: linkStore))
    _organizationStore = State(
      wrappedValue: dependencies.makeOrganizationSignInViewModel())
    _homeDictation = State(initialValue: dependencies.makeDictationViewModel())
  }
  public var body: some View {
    // The edge drag opens the sidebar only on the home screen; anywhere deeper it is the
    // system's swipe back.
    NessaSideDrawer(isOpen: $sidebar, edgeDragEnabled: path.isEmpty) {
      NessaSidebar(
        store: store,
        desktop: linkStore.current,
        organization: organizationStore.organization,
        onDecisions: { show([.decisions]) },
        onAgents: { show([.agents]) },
        tasks: tasksStore.available
          ? (tasksStore.counts(projectID: nil)[.active] ?? 0, { show([.tasks(project: nil)]) })
          : nil,
        onChannel: { show([.channel($0)]) },
        onOpenChat: { id in show([.chat(id: id, focusComposer: false)]) },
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
        fixed = true
        await gateways.connectAddress(
          "mock://development", credential: "", instance: "development")
        await cloudStore.load()
        return
      }
      if instance.isEmpty { instance = UUID().uuidString.lowercased() }
      // A fixed launch connection is the way in for this run; nothing moves it.
      if let connection = dependencies.launchConnection {
        fixed = true
        await gateways.connectAddress(
          connection.address, credential: connection.credential, instance: instance)
        if store.connected { address = connection.address }
        return
      }
      // Both are read, so each card shows what the phone keeps; `WayIn`
      // decides which one the session takes.
      await organizationStore.load()
      await linkStore.load()
      loaded = true
      enter()
      // Only for Settings and the pairing sheet: the account decides no way in.
      await cloudStore.load()
    }
    // A record read, made or removed moves the session to the way in the
    // phone now keeps; one made in the open pairing or sign-in sheet is the
    // person asking for it.
    .onChange(of: linkStore.current) { _, current in
      enter(made: pairing ? current.map(WayIn.desktop) : nil)
    }
    .onChange(of: linkStore.linkedDesktops) { _, _ in
      enter()
    }
    .onChange(of: organizationStore.organization) { _, organization in
      enter(made: signingIn ? organization.map(WayIn.organization) : nil)
    }
    .onChange(of: cloudStore.listedMacs) { _, macs in
      Task { await gateways.noteDirectoryRefresh(macs) }
    }
    // Tasks follow each connection as the inbox does; a new one opens a new feed, and one in
    // another scope starts from nothing. (Inbox and review watches run per live entry in
    // `GatewaysViewModel`.)
    .task(id: gateways.activeConnectionToken) {
      await tasksStore.follow(scope: store.deliveryScopeRevision, connected: store.connected)
    }
    .task(id: scenePhase) {
      guard !Task.isCancelled else { return }
      if scenePhase == .background {
        await gateways.setForeground(false)
      } else if scenePhase == .active {
        await gateways.setForeground(true)
      }
    }
    .onChange(of: gateways.activeScopeToken) { _, _ in
      // What another account or Mac held, tasks included, goes before anything new is read.
      tasksStore.enter(scope: store.deliveryScopeRevision)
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
        case .decisions:
          DecisionsView(
            store: store, onOpen: { id in path.append(.chat(id: id, focusComposer: false)) },
            onInspect: { id, project in path.append(.decision(id: id, project: project)) })
        case .decision(let id, let project):
          // Opening the chat replaces the pager, so going back returns to the inbox.
          DecisionPager(store: store, startID: id, project: project) { opened in
            path.removeLast()
            path.append(.chat(id: opened, focusComposer: false))
          }
        case .agents:
          AgentsView(
            store: store, onOpen: { id in path.append(.chat(id: id, focusComposer: false)) })
        case .tasks(let project):
          TasksView(
            tasks: tasksStore, store: store, projectID: project,
            onOpen: { path.append(.task($0)) })
        case .task(let id):
          TaskDetailView(tasks: tasksStore, store: store, taskID: id)
        case .channel(let channel):
          ChannelChatsView(
            store: store, channel: channel, dictation: dependencies.makeDictationViewModel(),
            outgoing: outgoing,
            onOpen: { id in path.append(.chat(id: id, focusComposer: false)) },
            // The default channel is no stored channel: a chat made without one lands there.
            onStart: { first, coordinator in
              outgoing.start(
                first, channel: channel.isDefault ? nil : channel.channelId,
                conversationID: coordinator, agent: channel.agent, store: store)
            },
            onShowThreads: { path.append(.projectThreads(channel)) })
        case .projectThreads(let channel):
          ProjectThreadsView(
            store: store, channel: channel, dictation: dependencies.makeDictationViewModel(),
            outgoing: outgoing,
            onOpen: { id in path.append(.chat(id: id, focusComposer: false)) },
            onStart: { start($0, channel: channel.isDefault ? nil : channel.channelId) },
            tasks: tasksStore.available
              ? (
                tasksStore.counts(projectID: channel.channelId)[.active] ?? 0,
                { path.append(.tasks(project: channel.channelId)) }
              ) : nil)
        case .settings:
          NessaSettingsView(
            store: store, desktop: linkStore, organization: organizationStore, cloud: cloudStore,
            onAccount: { path.append(.account) },
            onOrganization: { path.append(.organization) },
            onDevices: { path.append(.devices) },
            onArchived: { path.append(.archived) },
            onAbout: { path.append(.about) })
        case .account:
          AccountView(cloud: cloudStore) { pop(.account) }
        case .organization:
          OrganizationDetailView(
            store: store, organization: organizationStore, onRouteChanged: { enter() },
            onSignedOut: { pop(.organization) })
        case .devices:
          DevicesView(
            store: store, gateways: gateways, desktop: linkStore, organization: organizationStore,
            cloud: cloudStore,
            onMacDetail: { path.append(.macDetail($0)) },
            onOrganization: { path.append(.organization) },
            onConnect: connect(to:))
        case .macDetail(let id):
          MacDetailView(
            desktopID: id, store: store, gateways: gateways, desktop: linkStore,
            organization: organizationStore,
            onShowChats: { path.append(.linkedChats(id)) }, onConnect: connect,
            onSwitch: {
              linkStore.select(id)
              enter(asked: true)
            },
            canConnect: loaded || fixed, onRouteChanged: { enter() },
            onForgotten: { pop(.macDetail(id)) })
        case .about:
          AboutView()
        case .archived:
          ArchivedChatsView(store: store) { id in
            path.append(.chat(id: id, focusComposer: false))
          }
        case .linkedChats(let id):
          LinkedDesktopChatsView(desktopID: id, store: linkStore) {
            path.append(.linkedChat(id, $0))
          }
        case .linkedChat(let desktopID, let id):
          LinkedDesktopThreadView(desktopID: desktopID, store: linkStore, conversationID: id)
        }
      }
      .sheet(
        isPresented: $pairing,
        onDismiss: {
          pairingMac = nil
          if organizationNext {
            organizationNext = false
            signIn()
          }
        }
      ) {
        PairWithDesktopView(
          store: linkStore, cloud: cloudStore, organization: organizationStore,
          chosen: pairingMac
        ) {
          organizationNext = true
          pairing = false
        }
        .presentationBackground(MessagesStyle.background)
      }
      .sheet(isPresented: $signingIn) {
        OrganizationSignInView(store: organizationStore)
          .presentationBackground(MessagesStyle.background)
      }
      // One alert for every task screen: the list and a task's page are in the stack at once.
      .alert(
        "Tasks",
        isPresented: Binding(
          get: { tasksStore.error != nil }, set: { if !$0 { tasksStore.error = nil } })
      ) {
        Button("OK") { tasksStore.error = nil }
      } message: {
        Text(tasksStore.error ?? "")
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

  /// Moves the session to the way in the phone keeps, once launch has read
  /// both records; `GatewaysViewModel` keeps one live entry at a time.
  private func enter(made: WayIn? = nil, asked: Bool = false) {
    guard loaded else { return }
    let desktops = linkStore.linkedDesktops
    let currentDesktopID = linkStore.current?.id
    let organization = organizationStore.organization
    let savedAddress = address
    let surfaceInstance = instance
    Task {
      await gateways.sync(
        desktops: desktops,
        currentDesktopID: currentDesktopID,
        organization: organization,
        instance: surfaceInstance,
        savedAddress: savedAddress,
        made: made,
        asked: asked
      )
    }
  }

  private func connect() {
    if fixed {
      Task { await gateways.reconnectCurrent() }
    } else {
      enter(asked: true)
    }
  }

  private func signIn() {
    organizationStore.reset()
    signingIn = true
  }

  private func pair() {
    linkStore.reset()
    pairingMac = nil
    pairing = true
  }

  /// Connect to `mac`, picked in Devices: the pairing sheet shows the approval on that Mac.
  private func connect(to mac: CloudMac) {
    linkStore.reset()
    pairingMac = mac
    pairing = true
  }

  /// Back from `route`'s page when what it showed is gone, if it is still on top.
  private func pop(_ route: Route) {
    if path.last == route { path.removeLast() }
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
