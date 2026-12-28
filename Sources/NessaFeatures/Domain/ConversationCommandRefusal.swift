import Foundation

/// Only audited, operation-specific refusals can prove a sole dispatch had no effect.
public struct ConversationCommandRefusal: LocalizedError, Sendable, Equatable {
  public enum Reason: String, Sendable {
    case modelUnavailable, agentNotConfigured, imagesUnsupported
    case branchNotFound, folderOnOtherBranch, notARepository, copyNotMade, copiesNotOffered
  }
  public let command: PreparedConversationCommand
  public let reason: Reason
  public init(command: PreparedConversationCommand, reason: Reason) {
    self.command = command
    self.reason = reason
  }
  public var valid: Bool {
    switch (command, reason) {
    case (.create, .modelUnavailable), (.create, .agentNotConfigured),
      (.create, .branchNotFound), (.create, .folderOnOtherBranch), (.create, .notARepository),
      (.create, .copyNotMade), (.create, .copiesNotOffered),
      (.submit, .imagesUnsupported):
      true
    default: false
    }
  }
  public var errorDescription: String? {
    switch reason {
    case .modelUnavailable: "This model is no longer available. Choose another model."
    case .agentNotConfigured: "This agent is no longer available on the gateway."
    case .imagesUnsupported: "This chat’s model cannot receive photos. Start an image-capable chat."
    case .branchNotFound: "This branch is gone, or doesn’t have the project’s folder. Choose another one."
    case .folderOnOtherBranch: "The project’s folder is on another branch now. Choose again."
    case .copiesNotOffered: "This computer can’t give a chat its own copy. Start in the project’s folder."
    case .copyNotMade: "Your computer couldn’t make this chat’s own copy. Try again, or start in the project’s folder."
    case .notARepository: "This project’s folder has no branches to start from."
    }
  }
}
