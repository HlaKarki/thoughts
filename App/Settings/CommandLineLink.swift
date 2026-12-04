import Foundation

enum CommandLineState: Equatable, Sendable {
  case ready
  case missing
  case other(URL, replaceable: Bool)

  var canReplace: Bool {
    guard case .other(_, let replaceable) = self else { return false }
    return replaceable
  }
}

enum CommandLineLink {
  static let installFolder = URL(fileURLWithPath: "/usr/local/bin", isDirectory: true)
  static let searchFolders = [
    URL(fileURLWithPath: "/opt/homebrew/bin", isDirectory: true), installFolder,
  ]

  static func state(
    helper: URL, commandName: String, searchFolders: [URL] = searchFolders,
    installFolder: URL = installFolder
  ) -> CommandLineState {
    let fileManager = FileManager.default
    for folder in searchFolders {
      let link = folder.appendingPathComponent(commandName)
      guard (try? fileManager.attributesOfItem(atPath: link.path)) != nil else { continue }
      if link.resolvingSymlinksInPath().path == helper.resolvingSymlinksInPath().path {
        return .ready
      }
      let isSymlink =
        (try? link.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
      let inInstallFolder = folder.standardized.path == installFolder.standardized.path
      return .other(link, replaceable: isSymlink && inInstallFolder)
    }
    return .missing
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
