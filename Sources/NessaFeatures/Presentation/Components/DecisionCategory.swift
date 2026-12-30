/// A decision's kind in a word, such as "Command" or "Architecture".
enum DecisionCategory {
  static func label(for toolName: String) -> String {
    switch toolName.lowercased() {
    case "shell", "bash": "Command"
    case "": "Details"
    case "architecture": "Architecture"
    case "migration": "Migration"
    case "security": "Security"
    default: toolName.capitalized
    }
  }
}
