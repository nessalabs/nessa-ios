import SwiftUI

/// A project's folders and files as a list, and the field that searches them.
public enum FilesStyle {
  public static let rowHeight: CGFloat = NessaSpacing.minTapTarget
  public static let icon: CGFloat = 19
  public static let chevron: CGFloat = 14
}

/// A one-line field on a gray ground: a search, or a find in a file.
public struct WorkField: View {
  private let prompt: String
  @Binding private var text: String
  private let startsFocused: Bool
  private let submit: () -> Void
  @FocusState private var focused: Bool
  public init(
    _ prompt: String, text: Binding<String>, startsFocused: Bool = false,
    submit: @escaping () -> Void = {}
  ) {
    self.prompt = prompt
    _text = text
    self.startsFocused = startsFocused
    self.submit = submit
  }
  public var body: some View {
    HStack(spacing: NessaSpacing.xs) {
      NessaIcon(.search, size: FilesStyle.icon).foregroundStyle(WorkStyle.quietInk)
      TextField(prompt, text: $text)
        .font(WorkStyle.body)
        .foregroundStyle(WorkStyle.ink)
        .autocorrectionDisabled()
        #if os(iOS)
          .textInputAutocapitalization(.never)
        #endif
        .focused($focused)
        .onAppear { if startsFocused { focused = true } }
        .submitLabel(.search)
        .onSubmit(submit)
      if !text.isEmpty {
        Button { text = "" } label: {
          NessaIcon(.close, size: FilesStyle.chevron)
            .foregroundStyle(WorkStyle.quietInk)
            .frame(width: WorkStyle.fieldHeight, height: WorkStyle.fieldHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.nessaPress)
        .accessibilityLabel("Clear")
      }
    }
    .padding(.leading, NessaSpacing.sm)
    .padding(.trailing, text.isEmpty ? NessaSpacing.sm : 0)
    .frame(minHeight: WorkStyle.fieldHeight)
    .background(
      WorkStyle.fieldFill,
      in: RoundedRectangle(cornerRadius: WorkStyle.fieldRadius, style: .continuous))
  }
}
