import SwiftUI

/// The in-app viewer for text files (markdown, plain text, logs, code and data): a reading
/// column with comfortable margins, prose in the document type, source monospaced with a
/// quiet line-number gutter.
public enum TextFileStyle {
  /// The margin either side of the text.
  public static let horizontal: CGFloat = NessaSpacing.lg
  /// The space above the first line and below the last.
  public static let vertical: CGFloat = NessaSpacing.md
  /// Plain text and logs: the document body, lightly leaded.
  public static let prose = NessaDocumentStyle.body
  public static let proseLineSpacing: CGFloat = 4
  /// Code and data.
  public static let source = NessaType.mono
  public static let sourceLineSpacing: CGFloat = 2
  /// The line numbers beside source, and the gap between them and the code.
  public static let gutterInk = NessaColor.mutedForeground.opacity(0.6)
  public static let gutterGap: CGFloat = NessaSpacing.sm
  /// The width of one digit of the monospaced source font, to size the gutter.
  public static let gutterDigit: CGFloat = 8
  /// The note under a file shown only in part.
  public static let note = Font.system(size: 13)
  public static let noteInk = NessaColor.mutedForeground
  public static let ink = NessaDocumentStyle.bodyInk
  public static let background = NessaColor.background

  /// A markdown file's headings: steps from a title down to the body heading.
  public static func heading(_ level: Int) -> Font {
    switch level {
    case 1: return NessaDocumentStyle.title
    case 2: return Font.system(size: 19, weight: .semibold)
    default: return NessaDocumentStyle.heading
    }
  }
}
