import NessaDesignSystem
import SwiftUI

/// The person's settings, opened from their disc at the sidebar's foot: one card per group,
/// each row leading to a page of its own: the connection, and the chats archived from Agents.
/// The Nessa account row signs in or out in place.
struct NessaSettingsView: View {
  var store: MessagesViewModel
  var desktop: DesktopLinkViewModel
  var organization: OrganizationSignInViewModel
  var cloud: NessaCloudViewModel
  let onConnection: () -> Void
  let onArchived: () -> Void

  private var summary: ConnectionStatusSummary {
    ConnectionStatusSummary.resolve(
      store: store, desktop: desktop.linked, organization: organization.organization)
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: MessagesStyle.settingsGroupGap) {
        VStack(spacing: 0) {
          row("Connection", action: onConnection) {
            NessaStatusBadge(state: summary.state, label: summary.label)
          }
        }
        .font(MessagesStyle.body).nessaCard()
        if cloud.available {
          VStack(alignment: .leading, spacing: NessaSpacing.xs) {
            accountRow.font(MessagesStyle.body).nessaCard()
            Text(accountNote)
              .font(MessagesStyle.caption)
              .foregroundStyle(MessagesStyle.secondary)
              .padding(.horizontal, NessaSpacing.md)
          }
        }
        VStack(spacing: 0) {
          row("Archived chats", action: onArchived) { EmptyView() }
        }
        .font(MessagesStyle.body).nessaCard()
      }
      .padding(.horizontal, MessagesStyle.horizontal)
      .padding(.top, NessaSpacing.xs)
      .padding(.bottom, NessaSpacing.xl)
    }
    .messagesScrollEdges()
    .foregroundStyle(MessagesStyle.foreground)
    .messagesAmbientGround()
    .navigationTitle("Settings")
    .nessaInlineNavigationTitle()
    .toolbar { BarTitle("Settings") }
  }

  /// The Nessa account this phone is signed in to, and signing out of it.
  private var accountRow: some View {
    HStack(spacing: NessaSpacing.xs) {
      VStack(alignment: .leading, spacing: NessaSpacing.xxs) {
        Text("Nessa account")
        Text(accountDetail)
          .font(MessagesStyle.caption)
          .foregroundStyle(MessagesStyle.secondary)
          .lineLimit(1)
          .truncationMode(.middle)
      }
      .accessibilityElement(children: .combine)
      Spacer(minLength: NessaSpacing.md)
      if cloud.phase == .signingIn {
        ProgressView()
      } else if cloud.signedIn {
        Button("Sign out") { Task { await cloud.signOut() } }
          .foregroundStyle(MessagesStyle.danger)
          .buttonStyle(.nessaPress)
      } else {
        Button("Sign in") { cloud.signIn(findingMacs: false) }
          .foregroundStyle(MessagesStyle.link)
          .buttonStyle(.nessaPress)
      }
    }
    .padding(.horizontal, NessaSpacing.md)
    .padding(.vertical, NessaSpacing.xs)
    .frame(maxWidth: .infinity, minHeight: MessagesStyle.settingsRowHeight)
  }

  private var accountNote: String {
    if case .failed(let failure) = cloud.phase { return NessaCloudViewModel.sentence(failure) }
    return cloud.signedIn
      ? "Signing out keeps your Mac paired."
      : "Sign in with the account you use on your Mac so this phone can find it."
  }

  private var accountDetail: String {
    guard let account = cloud.account else { return "Not signed in" }
    return account.expired ? "\(account.displayName) · sign-in ended" : account.displayName
  }

  private func row<Detail: View>(
    _ title: String, action: @escaping () -> Void, @ViewBuilder detail: () -> Detail
  ) -> some View {
    Button(action: action) {
      HStack(spacing: NessaSpacing.xs) {
        Text(title)
        Spacer(minLength: NessaSpacing.md)
        detail()
        Image(systemName: "chevron.right").font(MessagesStyle.smallIcon)
          .foregroundStyle(MessagesStyle.separator)
      }
      .padding(.horizontal, NessaSpacing.md)
      .frame(maxWidth: .infinity, minHeight: MessagesStyle.settingsRowHeight)
      .contentShape(Rectangle())
    }
    .buttonStyle(.nessaPress)
    .accessibilityElement(children: .combine)
  }
}
