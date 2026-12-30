import Foundation
import NessaDesignSystem

/// One selectable option for project, agent, computer, or branch in ``NessaNewChatScreen``.
public struct NewChatOptionValue: Identifiable, Equatable, Hashable, Sendable {
  public let id: String
  public let label: String

  public init(id: String, label: String) {
    self.id = id
    self.label = label
  }
}

/// Plain values rendered by ``NessaNewChatScreen``.
public struct NewChatScreenValues: Equatable, Sendable {
  public let selectedProject: String
  public let selectedAgent: String
  public let selectedComputer: String
  public let selectedBranch: String
  public let projects: [NewChatOptionValue]
  public let agents: [NewChatOptionValue]
  public let computers: [NewChatOptionValue]
  public let branches: [NewChatOptionValue]
  public let isStarting: Bool
  public let errorMessage: String?

  public init(
    selectedProject: String = "No project",
    selectedAgent: String = "Default",
    selectedComputer: String = "This workstation",
    selectedBranch: String = "Current branch",
    projects: [NewChatOptionValue] = [],
    agents: [NewChatOptionValue] = [],
    computers: [NewChatOptionValue] = [],
    branches: [NewChatOptionValue] = [],
    isStarting: Bool = false,
    errorMessage: String? = nil
  ) {
    self.selectedProject = selectedProject
    self.selectedAgent = selectedAgent
    self.selectedComputer = selectedComputer
    self.selectedBranch = selectedBranch
    self.projects = projects
    self.agents = agents
    self.computers = computers
    self.branches = branches
    self.isStarting = isStarting
    self.errorMessage = errorMessage
  }

  /// Ordered configuration rows displayed in ``NessaPropertyList``.
  public var propertyItems: [NessaPropertyItem] {
    [
      .init(id: "project", label: "Project", value: selectedProject, showsChevron: !projects.isEmpty),
      .init(id: "agent", label: "Agent", value: selectedAgent, showsChevron: !agents.isEmpty),
      .init(id: "computer", label: "Computer", value: selectedComputer, showsChevron: computers.count > 1),
      .init(id: "branch", label: "Starting branch", value: selectedBranch, showsChevron: !branches.isEmpty),
    ]
  }
}
