import NessaDesignSystem
import SwiftUI

/// A site's own icon, or its letter on its color until there is one.
struct SiteMarkView: View {
  let title: String
  let address: String
  let gateway: GatewayID
  let project: String
  let browser: (any BrowserGateway)?
  @State private var icon: SiteIcon?

  var body: some View {
    WorkMark(fill: fill) {
      if let icon {
        icon.image.resizable().scaledToFit()
          .scaleEffect(icon.fills ? 1 : BrowserStyle.markShare)
      } else {
        Text(mark.letter).font(BrowserStyle.markLetter).foregroundStyle(BrowserStyle.markInk)
      }
    }
    .task(id: address) {
      icon = await SiteIcons.shared.icon(
        for: address, gateway: gateway, project: project, browser: browser)
    }
  }

  private var mark: SiteMark {
    SiteMark(title: title, address: address, colors: BrowserStyle.marks.count)
  }
  private var fill: Color {
    if icon != nil { return BrowserStyle.iconGround }
    return mark.color.map { BrowserStyle.marks[$0] } ?? BrowserStyle.localMark
  }
}

extension View {
  /// A field a command is typed into: it runs exactly as written.
  func commandInput() -> some View {
    autocorrectionDisabled()
      #if os(iOS)
        .textInputAutocapitalization(.never)
        .keyboardType(.asciiCapable)
      #endif
  }

  /// A field an address or a search is typed into: no corrections, and Return goes there.
  func browserAddressInput() -> some View {
    autocorrectionDisabled()
      .submitLabel(.go)
      #if os(iOS)
        .textInputAutocapitalization(.never)
        .keyboardType(.webSearch)
      #endif
  }
}
