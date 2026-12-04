import Foundation

struct AdminShell: Sendable {
  struct Cancelled: Error {}

  struct Failed: Error, Equatable {
    let message: String
  }

  private static let cancelledNumber = -128
  private static let queue = BlockingQueue("thoughts.settings.admin-shell")

  var run: @Sendable (String) async throws -> Void

  static let live = AdminShell { command in
    try await queue.run { try execute(command) }
  }

  static func script(for command: String) -> String {
    let escaped =
      command
      .replacingOccurrences(of: "\\", with: "\\\\")
      .replacingOccurrences(of: "\"", with: "\\\"")
    return "do shell script \"\(escaped)\" with administrator privileges"
  }

  private static func execute(_ command: String) throws {
    var error: NSDictionary?
    guard let script = NSAppleScript(source: script(for: command)) else {
      throw Failed(message: String(localized: "Couldn't ask macOS for permission"))
    }
    script.executeAndReturnError(&error)
    guard let error else { return }
    if error[NSAppleScript.errorNumber] as? Int == cancelledNumber { throw Cancelled() }
    let message = error[NSAppleScript.errorMessage] as? String
    throw Failed(message: message ?? String(localized: "macOS couldn't install the command"))
  }
}
