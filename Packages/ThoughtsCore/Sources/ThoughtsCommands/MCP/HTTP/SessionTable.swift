import Foundation
import MCP

actor SessionTable {
  static let limit = 16
  static let idleLimit = Duration.seconds(3600)

  private struct Entry {
    let transport: StatefulHTTPServerTransport
    var used: ContinuousClock.Instant
  }

  private struct FixedID: SessionIDGenerator {
    let id: String

    func generateSessionID() -> String { id }
  }

  private let server: ThoughtsMCPServer
  private let idleLimit: Duration
  private var sessions: [String: Entry] = [:]

  init(server: ThoughtsMCPServer, idleLimit: Duration = SessionTable.idleLimit) {
    self.server = server
    self.idleLimit = idleLimit
  }

  func response(to request: HTTPRequest) async -> HTTPResponse {
    guard let id = request.header(HTTPHeaderName.sessionID) else {
      return await open(with: request)
    }
    guard let entry = sessions[id] else {
      return .error(statusCode: 404, .invalidRequest("Unknown session"))
    }
    sessions[id]?.used = .now
    let response = await entry.transport.handleRequest(request)
    if request.method == "DELETE", response.statusCode == 200 { sessions[id] = nil }
    return response
  }

  func closeIdle() async {
    let oldest = ContinuousClock.now - idleLimit
    let idle = sessions.filter { $0.value.used < oldest }
    for id in idle.keys { sessions[id] = nil }
    for entry in idle.values { await entry.transport.disconnect() }
  }

  private func open(with request: HTTPRequest) async -> HTTPResponse {
    guard request.method == "POST", request.body.map(Self.isInitialize) == true else {
      return .error(statusCode: 400, .invalidRequest("Missing \(HTTPHeaderName.sessionID) header"))
    }
    await closeIdle()
    guard sessions.count < Self.limit else {
      return .error(statusCode: 503, .invalidRequest("Too many sessions are open"))
    }
    let id = UUID().uuidString
    let transport = StatefulHTTPServerTransport(sessionIDGenerator: FixedID(id: id))
    sessions[id] = Entry(transport: transport, used: .now)
    do {
      let running = try await server.start(transport: transport)
      Task {
        await running.finish()
        sessions[id] = nil
      }
    } catch {
      sessions[id] = nil
      return .error(statusCode: 500, .internalError(errorMessage(for: error)))
    }
    let response = await transport.handleRequest(request)
    if case .error = response {
      sessions[id] = nil
      await transport.disconnect()
    }
    return response
  }

  private static func isInitialize(_ body: Data) -> Bool {
    let message = try? JSONDecoder().decode([String: Value].self, from: body)
    return message?["method"]?.stringValue == Initialize.name
  }
}
