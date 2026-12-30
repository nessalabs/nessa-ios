import Foundation

/// Top-level segment choice on ``NessaChangesScreen``.
public enum ChangesTab: String, CaseIterable, Hashable, Sendable {
  case files = "Files"
  case guide = "Guide"
}

/// Plain value representing one changed file in a review list.
public struct ChangedFileValue: Identifiable, Equatable, Sendable {
  public let id: String
  public let path: String
  public let fileName: String
  public let folder: String
  public let additions: Int
  public let deletions: Int
  public let isReviewed: Bool
  public let isBinary: Bool

  public init(
    path: String,
    additions: Int,
    deletions: Int,
    isReviewed: Bool = false,
    isBinary: Bool = false
  ) {
    self.id = path
    self.path = path
    self.fileName = path.split(separator: "/").last.map(String.init) ?? path
    self.folder = path.split(separator: "/").dropLast().joined(separator: "/")
    self.additions = additions
    self.deletions = deletions
    self.isReviewed = isReviewed
    self.isBinary = isBinary
  }
}

/// Ordered guide section explaining a group of changes.
public struct ChangeGuideStepValue: Identifiable, Equatable, Sendable {
  public let id: Int
  public let title: String
  public let explanation: String
  public let filePaths: [String]

  public init(id: Int, title: String, explanation: String, filePaths: [String]) {
    self.id = id
    self.title = title
    self.explanation = explanation
    self.filePaths = filePaths
  }
}

/// Plain values rendered by ``NessaChangesScreen``.
public struct ChangesScreenValues: Equatable, Sendable {
  public let title: String
  public let comparedLabel: String?
  public let files: [ChangedFileValue]
  public let guideSteps: [ChangeGuideStepValue]
  public let selectedFilePath: String?
  public let isLoading: Bool
  public let errorMessage: String?

  public init(
    title: String = "Changes",
    comparedLabel: String? = nil,
    files: [ChangedFileValue] = [],
    guideSteps: [ChangeGuideStepValue] = [],
    selectedFilePath: String? = nil,
    isLoading: Bool = false,
    errorMessage: String? = nil
  ) {
    self.title = title
    self.comparedLabel = comparedLabel
    self.files = files
    self.guideSteps = guideSteps
    self.selectedFilePath = selectedFilePath
    self.isLoading = isLoading
    self.errorMessage = errorMessage
  }

  public var reviewedCount: Int {
    files.count(where: \.isReviewed)
  }

  public var totalAdditions: Int {
    files.reduce(0) { $0 + $1.additions }
  }

  public var totalDeletions: Int {
    files.reduce(0) { $0 + $1.deletions }
  }

  public var progressSummary: String {
    "\(reviewedCount) of \(files.count) reviewed"
  }
}
