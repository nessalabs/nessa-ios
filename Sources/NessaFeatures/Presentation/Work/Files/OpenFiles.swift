/// Every file open in the app, as far as it was read: its source showing, a find, the lines
/// picked and what is being asked about it. Folding an iPhone Duo makes the screen anew, which
/// then finds its file where it was; one gone back from starts afresh.
@MainActor final class OpenFiles {
  private var models: [NessaRoute: FileModel] = [:]

  /// `port` is the computer's as it is connected now.
  func file(
    _ path: String, of project: String, at line: Int?, on gateway: GatewayID,
    port: (any ProjectFilesGateway)?
  ) -> FileModel {
    let route = NessaRoute.place(.file(project: project, path: path, line: line), on: gateway)
    if let model = models[route] {
      model.use(port)
      return model
    }
    let model = FileModel(port: port, project: project, path: path, line: line)
    models[route] = model
    return model
  }

  /// Lets go of every file that is not among `routes`.
  func keep(_ routes: some Sequence<NessaRoute>) {
    guard !models.isEmpty else { return }
    let kept = Set(routes)
    models = models.filter { kept.contains($0.key) }
  }
}
