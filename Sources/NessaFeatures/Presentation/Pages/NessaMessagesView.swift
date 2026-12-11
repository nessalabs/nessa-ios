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
  @State private var path: [NessaRoute] = []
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
        gateways: gateways,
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
    .onChange(of: gateways.gatewayScopeRevisions) { oldScopes, newScopes in
      let affected = GatewaysViewModel.affectedGateways(from: oldScopes, to: newScopes)
      path = NessaRoute.pruning(path, removing: affected)
    }
    .onChange(of: gateways.activeScopeToken) { _, _ in
      // What another account or Mac held, tasks included, goes before anything new is read.
      tasksStore.enter(scope: store.deliveryScopeRevision)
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
        store: store, gatewayID: gateways.currentGatewayID, desktop: linkStore,
        organization: organizationStore,
        dictation: homeDictation, outgoing: outgoing,
        onMenu: openSidebar,
        onPair: pair,
        onSignIn: signIn,
        onCompose: compose,
        onStart: {
          start($0, channel: nil, gateway: gateways.currentGatewayID, targetStore: store)
        }
      )
      .navigationDestination(for: NessaRoute.self) { route in
        switch route {
        case .chat(let id, let focusComposer):
          if let targetStore = gateways.store(for: id.gateway) {
            NessaThreadView(
              store: targetStore, outgoing: outgoing, conversationID: id.raw,
              gatewayID: id.gateway,
              dictation: dependencies.makeDictationViewModel(), autoFocusComposer: focusComposer)
          } else {
            DisconnectedGatewayView()
          }
        case .decisions:
          DecisionsView(
            gateways: gateways,
            onOpen: { id in path.append(.chat(id: id, focusComposer: false)) },
            onInspect: { id, project in path.append(.decision(id: id, project: project)) })
        case .decision(let id, let project):
          if gateways.store(for: id.gateway) != nil {
            // Opening the chat replaces the pager, so going back returns to the inbox.
            DecisionPager(gateways: gateways, startID: id, project: project) { opened in
              path.removeLast()
              path.append(.chat(id: opened, focusComposer: false))
            }
          } else {
            DisconnectedGatewayView()
          }
        case .agents:
          AgentsView(
            gateways: gateways, onOpen: { id in path.append(.chat(id: id, focusComposer: false)) })
        case .tasks(let project):
          if let project {
            if let targetStore = gateways.store(for: project.gateway),
              let targetTasks = gateways.tasks(for: project.gateway)
            {
              TasksView(
                tasks: targetTasks, store: targetStore, projectID: project.raw,
                onOpen: {
                  path.append(.task(GatewayItemID(gateway: project.gateway, raw: $0)))
                })
            } else {
              DisconnectedGatewayView()
            }
          } else {
            let gw = gateways.currentGatewayID
            TasksView(
              tasks: tasksStore, store: store, projectID: nil,
              onOpen: { path.append(.task(GatewayItemID(gateway: gw, raw: $0))) })
          }
        case .task(let id):
          if let targetStore = gateways.store(for: id.gateway),
            let targetTasks = gateways.tasks(for: id.gateway)
          {
            TaskDetailView(tasks: targetTasks, store: targetStore, taskID: id.raw)
          } else {
            DisconnectedGatewayView()
          }
        case .channel(let item):
          if let targetStore = gateways.store(for: item.gateway) {
            let channel = item.value
            ChannelChatsView(
              store: targetStore, channel: channel, gatewayID: item.gateway,
              dictation: dependencies.makeDictationViewModel(),
              outgoing: outgoing,
              onOpen: { rawID in
                path.append(
                  .chat(
                    id: GatewayItemID(gateway: item.gateway, raw: rawID), focusComposer: false))
              },
              // The default channel is no stored channel: a chat made without one lands there.
              onStart: { first, coordinator in
                outgoing.start(
                  first, channel: channel.isDefault ? nil : channel.channelId,
                  conversationID: coordinator, agent: channel.agent,
                  gateway: item.gateway, store: targetStore)
              },
              onShowThreads: { path.append(.projectThreads(item)) })
          } else {
            DisconnectedGatewayView()
          }
        case .projectThreads(let item):
          if let targetStore = gateways.store(for: item.gateway) {
            let channel = item.value
            let targetTasks = gateways.tasks(for: item.gateway)
            ProjectThreadsView(
              store: targetStore, channel: channel, gatewayID: item.gateway,
              dictation: dependencies.makeDictationViewModel(),
              outgoing: outgoing,
              onOpen: { rawID in
                path.append(
                  .chat(
                    id: GatewayItemID(gateway: item.gateway, raw: rawID), focusComposer: false))
              },
              onStart: {
                start(
                  $0, channel: channel.isDefault ? nil : channel.channelId,
                  gateway: item.gateway, targetStore: targetStore)
              },
              tasks: targetTasks?.available == true
                ? (
                  targetTasks?.counts(projectID: channel.channelId)[.active] ?? 0,
                  {
                    path.append(
                      .tasks(
                        project: GatewayItemID(gateway: item.gateway, raw: channel.channelId)))
                  }
                ) : nil)
          } else {
            DisconnectedGatewayView()
          }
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
          let gw = gateways.currentGatewayID
          ArchivedChatsView(store: store) { rawID in
            path.append(.chat(id: GatewayItemID(gateway: gw, raw: rawID), focusComposer: false))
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
  private func pop(_ route: NessaRoute) {
    if path.last == route { path.removeLast() }
  }

  private func openSidebar() {
    withAnimation(reduceMotion ? nil : NessaDrawerStyle.motion) { sidebar = true }
  }

  private func closeSidebar() {
    withAnimation(reduceMotion ? nil : NessaDrawerStyle.motion) { sidebar = false }
  }

  /// Opens what the sidebar picked in place of whatever was open, as the sidebar closes.
  private func show(_ routes: [NessaRoute]) {
    path = routes
    closeSidebar()
  }

  /// Opens a new chat with `first` already in it, while the chat is made and the message sent
  /// behind it: a slow or failed send shows in the chat, never in the composer it left.
  private func start(
    _ first: HomeFirstMessage, channel: String?, gateway: GatewayID, targetStore: MessagesViewModel
  ) {
    let id = outgoing.start(first, channel: channel, gateway: gateway, store: targetStore)
    path.append(.chat(id: GatewayItemID(gateway: gateway, raw: id), focusComposer: false))
  }

  /// A new, empty chat, opened with its composer ready (on the current Mac).
  private func compose() {
    let targetStore = store
    let gateway = gateways.currentGatewayID
    Task {
      if let id = await targetStore.create() {
        show([.chat(id: GatewayItemID(gateway: gateway, raw: id), focusComposer: true)])
      }
    }
  }
}
