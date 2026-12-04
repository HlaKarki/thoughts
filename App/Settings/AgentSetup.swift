import Foundation

enum Agent: String, CaseIterable, Sendable {
  case claudeCode
  case codex
  case cursor
  case vsCode
  case other

  var name: String {
    switch self {
    case .claudeCode: "Claude Code"
    case .codex: "Codex"
    case .cursor: "Cursor"
    case .vsCode: "VS Code"
    case .other: "Other apps"
    }
  }
}

struct AgentSetup: Equatable, Sendable {
  enum Action: Equatable, Sendable {
    case copy(String)
    case open(URL)
  }

  let agent: Agent
  let action: Action

  static func serverName(bundleIdentifier: String?) -> String {
    bundleIdentifier?.hasSuffix(".debug") == true ? "thoughts-dev" : "thoughts"
  }

  static func setups(helper: URL, serverName: String) -> [AgentSetup] {
    let path = helper.path
    let command = "-- \(quoted(path)) mcp"
    return [
      AgentSetup(agent: .claudeCode, action: .copy("claude mcp add \(serverName) \(command)")),
      AgentSetup(agent: .codex, action: .copy("codex mcp add \(serverName) \(command)")),
      AgentSetup(agent: .cursor, action: .open(cursorLink(path: path, serverName: serverName))),
      AgentSetup(agent: .vsCode, action: .open(vsCodeLink(path: path, serverName: serverName))),
      AgentSetup(agent: .other, action: .copy(mcpServersJSON(path: path, serverName: serverName))),
    ]
  }

  static func isTranslocated(_ bundle: URL) -> Bool {
    bundle.pathComponents.contains("AppTranslocation")
  }

  static func quoted(_ text: String) -> String {
    "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
  }

  private struct Server: Encodable {
    var name: String?
    let command: String
    let args = ["mcp"]
  }

  private static func json(_ value: some Encodable) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return String(decoding: (try? encoder.encode(value)) ?? Data(), as: UTF8.self)
  }

  private static func cursorLink(path: String, serverName: String) -> URL {
    let config = Data(json(Server(command: path)).utf8).base64EncodedString()
    let encoded = config.addingPercentEncoding(withAllowedCharacters: .urlQueryValue) ?? config
    return URL(
      string: "cursor://anysphere.cursor-deeplink/mcp/install?name=\(serverName)&config=\(encoded)")!
  }

  private static func vsCodeLink(path: String, serverName: String) -> URL {
    let payload = json(Server(name: serverName, command: path))
    let encoded = payload.addingPercentEncoding(withAllowedCharacters: .componentValue) ?? payload
    return URL(string: "vscode:mcp/install?\(encoded)")!
  }

  private static func mcpServersJSON(path: String, serverName: String) -> String {
    let command = json(path)
    return """
      {
        "mcpServers": {
          "\(serverName)": {
            "command": \(command),
            "args": ["mcp"]
          }
        }
      }
      """
  }
}

extension CharacterSet {
  fileprivate static let urlQueryValue = CharacterSet.alphanumerics.union(
    CharacterSet(charactersIn: "-._~"))
  fileprivate static let componentValue = CharacterSet.alphanumerics.union(
    CharacterSet(charactersIn: "-_.!~*'()"))
}
