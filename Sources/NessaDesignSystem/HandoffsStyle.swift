import SwiftUI

/// Chats handed from one person to another.
public enum HandoffsStyle {
  public static let person: CGFloat = 36
  public static let largePerson: CGFloat = 44
  public static let title = Font.system(.title3, weight: .semibold)
  public static let detail = Font.system(.footnote)
  public static let factHeight: CGFloat = 48
  public static let factIcon: CGFloat = 20
  public static let gap: CGFloat = 18
}

/// A person's initial on their own calm color. The same name is the same color everywhere and
/// on every launch.
public struct PersonDisc: View {
  private let name: String
  private let size: CGFloat
  public init(_ name: String, size: CGFloat) {
    self.name = name
    self.size = size
  }
  private static let fills: [Color] = [
    Color(hex: 0x8A5BB8), Color(hex: 0x3C7F73), Color(hex: 0x3B6FB5), Color(hex: 0xA8643C),
    Color(hex: 0x9A4E6B), Color(hex: 0x5E7A3A),
  ]
  static func fill(_ name: String) -> Int {
    Int(name.lowercased().utf8.reduce(UInt32(0)) { ($0 &* 31) &+ UInt32($1) } % UInt32(fills.count))
  }
  public var body: some View {
    Text(name.first.map { String($0).uppercased() } ?? "?")
      .font(.system(size: size * 0.42, weight: .semibold))
      .foregroundStyle(.white)
      .frame(width: size, height: size)
      .background(Self.fills[Self.fill(name)], in: Circle())
      .accessibilityHidden(true)
  }
}
