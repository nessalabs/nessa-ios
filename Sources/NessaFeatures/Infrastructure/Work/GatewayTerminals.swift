import Foundation

/// The gateway's `terminals.*`. A terminal shown here is a view under a name of its own, let go
/// when its reader leaves. It is never focused: that would take the size from the computer.
struct GatewayTerminals: TerminalsGateway {
  let client: NessaGatewayClient

  func terminals() async throws -> AsyncStream<[NessaTerminal]> {
    let changes = await client.events("terminals.listChanged")
    let now: Listed = try await client.workRequest("terminals.list", params: Nothing())
    let (stream, continuation) = AsyncStream<[NessaTerminal]>.makeStream(
      bufferingPolicy: .bufferingNewest(1))
    continuation.yield(now.items.map(\.terminal))
    let reading = Task {
      for await change in changes {
        guard let told = try? JSONDecoder().decode(Changed.self, from: change) else { continue }
        continuation.yield(told.terminals.map(\.terminal))
      }
      continuation.finish()
    }
    continuation.onTermination = { _ in reading.cancel() }
    return stream
  }

  func open(in project: String?) async throws -> NessaTerminal {
    let answer: Opened = try await client.workAction(
      "terminals.open", Open(projectId: project, cols: Self.newFit.cols, rows: Self.newFit.rows)
    ) { $0.requestId = $1 }
    return answer.terminal.terminal
  }

  func show(_ id: String, fit: TerminalFit) async throws -> ShownTerminal {
    let view = "phone-\(UUID().uuidString.lowercased())"
    let told = await client.events("terminals.outputAdded")
    let (messages, continuation) = AsyncThrowingStream<TerminalMessage, any Error>.makeStream()
    let reading = Task.detached {
      var wire = TerminalWire()
      do {
        for await event in told {
          let output = try JSONDecoder().decode(Output.self, from: event)
          guard output.terminalId == id, output.viewId == view else { continue }
          if let message = try wire.read(Data(output.message.utf8)) { continuation.yield(message) }
        }
        continuation.finish(throwing: NessaGatewayError.disconnected)
      } catch { continuation.finish(throwing: error) }
    }
    do {
      let _: Ignored = try await client.workRequest(
        "terminals.attach",
        params: View(terminalId: id, viewId: view, cols: fit.cols, rows: fit.rows))
    } catch {
      reading.cancel()
      throw error
    }
    continuation.onTermination = { [client] _ in
      reading.cancel()
      Task {
        let _: Ignored? = try? await client.workRequest(
          "terminals.detach", params: Detach(terminalId: id, viewId: view))
      }
    }
    return ShownTerminal(
      messages: messages,
      fit: { [client] fit in
        let _: Ignored = try await client.workRequest(
          "terminals.fit",
          params: View(terminalId: id, viewId: view, cols: fit.cols, rows: fit.rows))
      },
      read: { [client] rows in
        let _: Ignored = try await client.workRequest(
          "terminals.getHistory",
          params: Read(terminalId: id, viewId: view, start: rows.lowerBound, count: rows.count))
      })
  }

  func write(_ text: String, to id: String) async throws {
    let bytes = Data(text.utf8)
    var at = 0
    while at < bytes.count {
      let part = bytes[at..<min(bytes.count, at + Self.writeBytes)]
      let _: Ignored = try await client.workRequest(
        "terminals.write", params: Write(terminalId: id, data: part.base64EncodedString()))
      at += part.count
    }
  }

  func rename(_ id: String, to title: String) async throws {
    let _: Ignored = try await client.workRequest(
      "terminals.rename",
      params: Rename(terminalId: id, title: String(title.prefix(Self.longestName))))
  }

  func close(_ id: String) async throws {
    let _: Ignored = try await client.workRequest("terminals.close", params: Close(terminalId: id))
  }

  /// A new terminal's size until a view shows it.
  private static let newFit = TerminalFit(cols: 80, rows: 24)
  private static let writeBytes = 32 * 1024
  private static let longestName = 80

  private struct Nothing: Encodable {}
  private struct Ignored: Decodable {}
  private struct Listed: Decodable { let items: [Summary] }
  private struct Changed: Decodable { let terminals: [Summary] }
  private struct Opened: Decodable { let terminal: Summary }
  private struct Open: Encodable {
    var requestId: String?
    let projectId: String?
    let cols, rows: Int
  }
  private struct View: Encodable {
    let terminalId, viewId: String
    let cols, rows: Int
  }
  private struct Detach: Encodable { let terminalId, viewId: String }
  private struct Read: Encodable {
    let terminalId, viewId: String
    let start, count: Int
  }
  private struct Write: Encodable { let terminalId, data: String }
  private struct Rename: Encodable { let terminalId, title: String }
  private struct Close: Encodable { let terminalId: String }
  private struct Output: Decodable { let terminalId, viewId, message: String }
  struct Summary: Decodable {
    private static let computerItself = "here"
    struct Program: Decodable { let msg, title: String? }
    let terminalId, title, kind, folder, runsOn, state: String
    let projectId, sessionId: String?
    let startedAtMs: Double
    let exitStatus: Int?
    let endedAtMs: Double?
    let programStatus: Program?
    var terminal: NessaTerminal {
      NessaTerminal(
        id: terminalId, title: title, command: kind == "run", project: projectId, chat: sessionId,
        folder: folder, runsOn: runsOn == Self.computerItself ? nil : runsOn,
        startedAtMs: startedAtMs, running: state == "running",
        exitStatus: exitStatus, endedAtMs: endedAtMs,
        status: programStatus?.msg ?? programStatus?.title)
    }
  }
}
