import Foundation

extension ProjectWork {
  /// Every port answering with sample data, for development builds and previews.
  static func sample() -> ProjectWork {
    ProjectWork(
      changes: SampleChanges(), files: SampleProjectFiles(), github: SampleGitHub(),
      artifacts: SampleArtifacts(), terminals: SampleTerminals(), browser: SampleBrowser(),
      handoffs: SampleHandoffs(), starting: SampleWorkStarting())
  }
}

func sampleTime(minutesAgo minutes: Double) -> Double {
  (Date().timeIntervalSince1970 - minutes * 60) * 1000
}
