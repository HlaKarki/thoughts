import Foundation

enum CommandLineState: Equatable, Sendable {
  case ready
  case missing
  case other(URL)

  var canReplace: Bool {
    guard case .other(let url) = self else { return false }
    return (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
  }
}

enum CommandLineLink {
  static let installFolder = URL(fileURLWithPath: "/usr/local/bin", isDirectory: true)
  static let searchFolders = [
    installFolder, URL(fileURLWithPath: "/opt/homebrew/bin", isDirectory: true),
  ]

  static func state(
    helper: URL, commandName: String, searchFolders: [URL] = searchFolders
  ) -> CommandLineState {
    let target = helper.resolvingSymlinksInPath().path
    var other: URL?
    for folder in searchFolders {
      let link = folder.appendingPathComponent(commandName)
      guard (try? FileManager.default.attributesOfItem(atPath: link.path)) != nil else { continue }
      if link.resolvingSymlinksInPath().path == target { return .ready }
      other = other ?? link
    }
    return other.map(CommandLineState.other) ?? .missing
  }

  static func command(helper: URL, commandName: String) -> String {
    let folder = AgentSetup.quoted(installFolder.path)
    let link = AgentSetup.quoted(installFolder.appendingPathComponent(commandName).path)
    return "mkdir -p \(folder) && ln -sfn \(AgentSetup.quoted(helper.path)) \(link)"
  }

  static func install(helper: URL, commandName: String, shell: AdminShell) async throws {
    try await shell.run(command(helper: helper, commandName: commandName))
  }
}
