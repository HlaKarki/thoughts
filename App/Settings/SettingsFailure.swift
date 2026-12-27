import Foundation

struct SettingsFailure: Equatable {
  enum Kind {
    case move, folderChange, login, commandLine
  }

  let kind: Kind
  let message: String

  var title: String {
    switch kind {
    case .move: String(localized: "Couldn't move your thoughts")
    case .folderChange: String(localized: "Couldn't finish changing the folder")
    case .login: String(localized: "Couldn't change Open at login")
    case .commandLine: String(localized: "Couldn't install the thoughts command")
    }
  }
}
