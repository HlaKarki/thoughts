import Foundation

enum Agent: String, CaseIterable, Sendable {
  case claudeCode
  case codex
  case claudeDesktop
  case cursor
  case vsCode
  case lmStudio
  case zed
  case openCode
  case claudeDuet
  case other

  var name: String {
    switch self {
    case .claudeCode: "Claude Code"
    case .codex: "Codex"
    case .claudeDesktop: "Claude Desktop"
    case .cursor: "Cursor"
    case .vsCode: "VS Code"
    case .lmStudio: "LM Studio"
    case .zed: "Zed"
    case .openCode: "OpenCode"
    case .claudeDuet: "Claude Duet"
    case .other: "Other apps"
    }
  }

  var bundleIdentifier: String? {
    switch self {
    case .claudeDesktop: "com.anthropic.claudefordesktop"
    case .cursor: "com.todesktop.230313mzl4w4u92"
    case .vsCode: "com.microsoft.VSCode"
    case .lmStudio: "ai.elementlabs.lmstudio"
    case .zed: "dev.zed.Zed"
    case .claudeDuet: "com.anthropic.aibo.macOS"
    case .claudeCode, .codex, .openCode, .other: nil
    }
  }

  var minimumVersion: String? {
    self == .lmStudio ? "0.3.17" : nil
  }
}

struct AgentSetup: Equatable, Sendable {
  enum Action: Equatable, Sendable {
    case copy(String)
    case open(URL)
    case install(MCPBundle)
    case folder

    var needsApp: Bool {
      switch self {
      case .open, .install, .folder: true
      case .copy: false
      }
    }
  }

  let agent: Agent
  let action: Action

  static func serverName(bundleIdentifier: String?) -> String {
    bundleIdentifier?.hasSuffix(".debug") == true ? "thoughts-dev" : "thoughts"
  }

  static func setups(helper: URL, serverName: String, version: String) -> [AgentSetup] {
    let path = helper.path
    let command = "-- \(quoted(path)) mcp"
    let bundle = MCPBundle(helper: helper, serverName: serverName, version: version)
    return [
      AgentSetup(
        agent: .claudeCode, action: .copy("claude mcp add --scope user \(serverName) \(command)")),
      AgentSetup(agent: .codex, action: .copy("codex mcp add \(serverName) \(command)")),
      AgentSetup(agent: .claudeDesktop, action: .install(bundle)),
      AgentSetup(agent: .cursor, action: .open(cursorLink(path: path, serverName: serverName))),
      AgentSetup(agent: .vsCode, action: .open(vsCodeLink(path: path, serverName: serverName))),
      AgentSetup(
        agent: .lmStudio, action: .open(lmStudioLink(path: path, serverName: serverName))),
      AgentSetup(
        agent: .zed,
        action: .copy(serversJSON(key: "context_servers", path: path, serverName: serverName))),
      AgentSetup(
        agent: .openCode, action: .copy("opencode mcp add --global \(serverName) \(command)")),
      AgentSetup(agent: .claudeDuet, action: .folder),
      AgentSetup(
        agent: .other,
        action: .copy(serversJSON(key: "mcpServers", path: path, serverName: serverName))),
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

  private static func encodedConfig(path: String) -> String {
    let config = Data(json(Server(command: path)).utf8).base64EncodedString()
    return config.addingPercentEncoding(withAllowedCharacters: .urlQueryValue) ?? config
  }

  private static func cursorLink(path: String, serverName: String) -> URL {
    let encoded = encodedConfig(path: path)
    return URL(
      string: "cursor://anysphere.cursor-deeplink/mcp/install?name=\(serverName)&config=\(encoded)")!
  }

  private static func lmStudioLink(path: String, serverName: String) -> URL {
    URL(string: "lmstudio://add_mcp?name=\(serverName)&config=\(encodedConfig(path: path))")!
  }

  private static func vsCodeLink(path: String, serverName: String) -> URL {
    let payload = json(Server(name: serverName, command: path))
    let encoded = payload.addingPercentEncoding(withAllowedCharacters: .componentValue) ?? payload
    return URL(string: "vscode:mcp/install?\(encoded)")!
  }

  private static func serversJSON(key: String, path: String, serverName: String) -> String {
    let command = json(path)
    return """
      {
        "\(key)": {
          "\(serverName)": {
            "command": \(command),
            "args": ["mcp"]
          }
        }
      }
      """
  }
}

enum AppVersion {
  static func read(_ app: URL) -> String? {
    let info = app.appendingPathComponent("Contents/Info.plist")
    return NSDictionary(contentsOf: info)?["CFBundleShortVersionString"] as? String
  }

  static func isBefore(_ version: String, _ other: String) -> Bool {
    let mine = numbers(version)
    let theirs = numbers(other)
    guard !mine.isEmpty, !theirs.isEmpty else { return false }
    for index in 0..<max(mine.count, theirs.count) {
      let left = index < mine.count ? mine[index] : 0
      let right = index < theirs.count ? theirs[index] : 0
      if left != right { return left < right }
    }
    return false
  }

  private static func numbers(_ version: String) -> [Int] {
    version.split(separator: ".").map { Int($0.prefix(while: \.isNumber)) ?? 0 }
  }
}

extension CharacterSet {
  fileprivate static let urlQueryValue = CharacterSet.alphanumerics.union(
    CharacterSet(charactersIn: "-._~"))
  fileprivate static let componentValue = CharacterSet.alphanumerics.union(
    CharacterSet(charactersIn: "-_.!~*'()"))
}
