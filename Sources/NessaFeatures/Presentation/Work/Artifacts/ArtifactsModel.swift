import Foundation
import Observation

/// A project's artifacts as they are listed: the pages read so far for one filter.
@MainActor @Observable final class ArtifactsModel {
  private(set) var items: Loaded<[LibraryArtifact]> = .loading
  /// The kinds there are to choose from.
  private(set) var kinds: [LibraryArtifact.Kind] = []
  /// What `items` was read for.
  private(set) var filter = ArtifactFilter()
  /// Reading the next page failed; it waits to be asked again.
  private(set) var stuck = false
  private var next: String?
  @ObservationIgnored private var paging = false
  /// Whether there are more after the ones read.
  var hasMore: Bool { next != nil }
  /// Goes up with every first page asked for, so an answer that was overtaken is dropped.
  @ObservationIgnored private var turn = 0

  /// Reads the first page again. For the same filter the pages after it stay, so the list
  /// doesn't jump; what is shown also stays while a new filter is read.
  func read(_ wanted: ArtifactFilter, from port: (any ArtifactsGateway)?, in project: String) async {
    _ = await read(wanted, from: port, in: project, keepingRest: true)
  }

  /// Whether the page came, or a newer read took over.
  private func read(
    _ wanted: ArtifactFilter, from port: (any ArtifactsGateway)?, in project: String,
    keepingRest: Bool
  ) async -> Bool {
    turn += 1
    let mine = turn
    if case .failed = items { items = .loading }
    do {
      guard let port else { throw WorkRefusal.notOffered }
      let page = try await port.artifacts(in: project, matching: wanted, after: nil)
      guard mine == turn, !Task.isCancelled else { return true }
      let shown = keepingRest && wanted == filter ? items.value ?? [] : []
      let rest = Self.rest(of: shown, after: page.items)
      items = .ready(page.items + rest)
      if rest.isEmpty { next = page.next }
      if let kinds = page.kinds { self.kinds = kinds }
      filter = wanted
      stuck = false
      return true
    } catch {
      guard mine == turn, !Task.isCancelled else { return true }
      // A list that is there is worth more than a word about not reading it again.
      if wanted == filter, items.value != nil { return false }
      filter = wanted
      items = .failed(WorkCopy.reason(error))
      return false
    }
  }

  /// Reads on once the last one is on screen.
  func readMore(from port: (any ArtifactsGateway)?, in project: String) async {
    guard let port, let after = next, let shown = items.value, !paging else { return }
    paging = true
    stuck = false
    defer { paging = false }
    let mine = turn
    do {
      let page = try await port.artifacts(in: project, matching: filter, after: after)
      guard mine == turn else { return }
      let known = Set(shown.map(\.id))
      items = .ready(shown + page.items.filter { !known.contains($0.id) })
      next = page.next
    } catch {
      guard mine == turn, !Task.isCancelled else { return }
      // The place in the list is from before the computer's library changed: the list starts
      // over, and reads on from there.
      if (error as? WorkRefusal)?.code == "invalid_request" {
        let started = await read(filter, from: port, in: project, keepingRest: false)
        if !started { stuck = true }
      } else {
        stuck = true
      }
    }
  }

  /// What was listed after the last one of a page that was read again.
  private static func rest(
    of shown: [LibraryArtifact], after page: [LibraryArtifact]
  ) -> [LibraryArtifact] {
    guard let last = page.last, let place = shown.firstIndex(where: { $0.id == last.id }) else {
      return []
    }
    let known = Set(page.map(\.id))
    return shown[(place + 1)...].filter { !known.contains($0.id) }
  }
}
