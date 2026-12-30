import SwiftUI

/// A Nessa icon where only a picture is taken, as in the system's own bars, in the color given
/// there.
struct NessaIconImage: View {
  private let name: NessaIconName
  private let size: CGFloat

  init(_ name: NessaIconName, size: CGFloat) {
    self.name = name
    self.size = size
  }

  var body: some View {
    NessaPicture.of(Key(name: name, size: size), template: true) {
      NessaIcon(name, size: size).foregroundStyle(.black)
    }?
    .renderingMode(.template)
  }

  private struct Key: Hashable {
    let name: NessaIconName
    let size: CGFloat
  }
}

/// A button's face in the system's bar: the bar shows the icon and gives it its glass, and
/// writes the name beside it where it has to put the button into a menu.
struct NessaBarLabel: View {
  let name: String
  let icon: NessaIconName
  var lit = false

  var body: some View {
    Label { Text(name) } icon: { NessaIconImage(icon, size: WorkStyle.tabIcon) }
      .foregroundStyle(lit ? NessaColor.accentInk : NessaColor.ink)
  }
}
