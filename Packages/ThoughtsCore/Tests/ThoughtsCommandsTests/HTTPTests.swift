import Foundation
import MCP
import Testing
import ThoughtsCore

@testable import ThoughtsCommands

private final class HTTPScratch {
  let root = FileManager.default.temporaryDirectory
    .appendingPathComponent("http-tests-\(UUID().uuidString)")

  init() {
    try! FileManager.default.createDirectory(
      at: root.appendingPathComponent("Thoughts"), withIntermediateDirectories: true)
  }

  deinit {
    try? FileManager.default.removeItem(at: root)
  }

  var server: ThoughtsMCPServer {
    let location = StorageLocation(
      environment: ["THOUGHTS_DIR": root.appendingPathComponent("Thoughts").path], home: root)
    return ThoughtsMCPServer(
      environment: CommandEnvironment(
        location: location, indexURL: location.indexURL, recognizer: nil, stdin: { nil },
        out: { _ in }, err: { _ in }))
  }
}

private let initializeBody =
  #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"Web Client","version":"1"}}}"#

private func send(
  _ body: String, to host: HTTPHost, token: String?, session: String? = nil,
  method: String = "POST"
) async throws -> (status: Int, session: String?, text: String) {
  var request = URLRequest(url: try #require(URL(string: host.url)))
  request.httpMethod = method
  if method == "POST" { request.httpBody = Data(body.utf8) }
  request.setValue("application/json", forHTTPHeaderField: "Content-Type")
  request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
  if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
  if let session { request.setValue(session, forHTTPHeaderField: "Mcp-Session-Id") }
  let (data, response) = try await URLSession.shared.data(for: request)
  let http = try #require(response as? HTTPURLResponse)
  return (
    http.statusCode, http.value(forHTTPHeaderField: "Mcp-Session-Id"),
    String(decoding: data, as: UTF8.self)
  )
}

private func serving(
  bodyLimit: Int = LocalRequestValidator.bodyLimit,
  _ body: (HTTPHost) async throws -> Void
) async throws {
  let scratch = HTTPScratch()
  let host = try await HTTPHost.bind(
    port: 0, token: "secret", server: scratch.server, bodyLimit: bodyLimit)
  let running = Task { try await host.run() }
  defer { running.cancel() }
  try await body(host)
}

@Test(.timeLimit(.minutes(1))) func anHTTPClientOpensASessionUsesItAndEndsIt() async throws {
  try await serving { (host: HTTPHost) async throws -> Void in
    let opened = try await send(initializeBody, to: host, token: "secret")
    #expect(opened.status == 200)
    let session = try #require(opened.session)
    let added = try await send(
      #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"add_thought","arguments":{"text":"over http"}}}"#,
      to: host, token: "secret", session: session)
    #expect(added.status == 200)
    #expect(added.text.contains("over http"))
    #expect(added.text.contains("Web Client"))
    let ended = try await send("", to: host, token: "secret", session: session, method: "DELETE")
    #expect(ended.status == 200)
    let gone = try await send(
      #"{"jsonrpc":"2.0","id":3,"method":"tools/list"}"#, to: host, token: "secret",
      session: session)
    #expect(gone.status == 404)
  }
}

@Test(.timeLimit(.minutes(1))) func aRequestWithoutTheTokenIsRefused() async throws {
  try await serving(bodyLimit: 4096) { (host: HTTPHost) async throws -> Void in
    for token in [nil, "wrong", ""] {
      #expect(try await send(initializeBody, to: host, token: token).status == 401)
    }
    let large = String(repeating: "x", count: 5000)
    #expect(try await send(large, to: host, token: "secret").status == 413)
    #expect(try await send(initializeBody, to: host, token: "secret").status == 200)
  }
}

@Test(.timeLimit(.minutes(1))) func aSeventeenthSessionIsRefused() async throws {
  try await serving { (host: HTTPHost) async throws -> Void in
    for _ in 0..<SessionTable.limit {
      #expect(try await send(initializeBody, to: host, token: "secret").status == 200)
    }
    #expect(try await send(initializeBody, to: host, token: "secret").status == 503)
  }
}

@Test func anIdleSessionIsClosed() async throws {
  let table = SessionTable(server: HTTPScratch().server, idleLimit: .zero)
  let opened = await table.response(
    to: HTTPRequest(
      method: "POST",
      headers: [
        "Host": "127.0.0.1:1", "Content-Type": "application/json",
        "Accept": "application/json, text/event-stream",
      ], body: Data(initializeBody.utf8), path: HTTPHost.path))
  let id = try #require(opened.headers[HTTPHeaderName.sessionID])
  await table.closeIdle()
  let later = await table.response(
    to: HTTPRequest(method: "POST", headers: [HTTPHeaderName.sessionID: id]))
  #expect(later.statusCode == 404)
}

@Test func onlyThisMacsNamesAndOriginsPass() {
  let validator = LocalRequestValidator(port: 7391, token: "secret")
  func status(_ host: String?, origin: String? = nil) -> Int? {
    var headers = ["authorization": "Bearer secret"]
    headers["host"] = host
    headers["origin"] = origin
    return validator.refusal(of: HTTPRequest(method: "POST", headers: headers))?.statusCode
  }
  #expect(status("127.0.0.1:7391") == nil)
  #expect(status("localhost:7391", origin: "http://localhost:7391") == nil)
  for host in [nil, "evil.example", "evil.example:7391", "127.0.0.1", "127.0.0.1:80"] {
    #expect(status(host) == 421)
  }
  for origin in ["https://evil.example", "null", "http://localhost:3000"] {
    #expect(status("127.0.0.1:7391", origin: origin) == 403)
  }
}

@Test func aPortInUseIsReported() async throws {
  try await serving { (host: HTTPHost) async throws -> Void in
    await #expect(throws: ThoughtsError.io("Port \(host.port) is already in use")) {
      _ = try await HTTPHost.bind(port: host.port, token: "secret", server: HTTPScratch().server)
    }
  }
}

@Test func theTokenIsMadeOnceAndOnlyTheOwnerCanReadIt() throws {
  let scratch = HTTPScratch()
  let folder = scratch.root.appendingPathComponent("Support")
  let token = try MCPToken.load(from: folder)
  #expect(token.count == 64)
  let file = folder.appendingPathComponent(MCPToken.fileName)
  func permissions() throws -> Int? {
    try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
  }
  #expect(try permissions() == 0o600)
  try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
  #expect(try MCPToken.load(from: folder) == token)
  #expect(try permissions() == 0o600)
  #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == [MCPToken.fileName])
}
