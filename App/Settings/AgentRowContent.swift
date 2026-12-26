import Foundation

struct AgentRowContent: Equatable {
  var note: RowNote?
  var status: RowStatus?
  var button: String?
}

extension AgentRowContent {
  init(
    setup: AgentSetup, isMissing: Bool, isOutdated: Bool, openFailed: Bool, isOutOfReach: Bool
  ) {
    let agent = setup.agent
    if isMissing {
      status = .plain(String(localized: "Not installed"))
      button = setup.action.needsApp ? nil : agent.buttonTitle
    } else if isOutdated, let floor = agent.minimumVersion {
      status = .plain(String(localized: "Needs \(agent.name) \(floor) or later"))
    } else if openFailed {
      let failure = String(localized: "Couldn't open")
      if agent.help == nil { status = .warning(failure) } else { note = .warning(failure) }
      button = agent.buttonTitle
    } else if isOutOfReach, setup.action == .folder {
      note = .warning(
        String(localized: "Can't reach iCloud Drive or Library. Move it in Storage."))
    } else {
      note = agent.help.map(RowNote.help)
      button = agent.buttonTitle
    }
  }
}

extension Agent {
  var spokenButtonTitle: String {
    switch self {
    case .claudeCode, .codex, .openCode: String(localized: "Copy command for \(name)")
    case .zed, .other: String(localized: "Copy JSON for \(name)")
    case .claudeDuet: String(localized: "Copy path for \(name)")
    case .claudeDesktop, .cursor, .vsCode, .lmStudio: buttonTitle
    }
  }

  fileprivate var buttonTitle: String {
    switch self {
    case .claudeCode, .codex, .openCode: String(localized: "Copy command")
    case .claudeDesktop: String(localized: "Add to Claude")
    case .cursor: String(localized: "Add to Cursor")
    case .vsCode: String(localized: "Add to VS Code")
    case .lmStudio: String(localized: "Add to LM Studio")
    case .zed, .other: String(localized: "Copy JSON")
    case .claudeDuet: String(localized: "Copy path")
    }
  }

  fileprivate var help: String? {
    self == .claudeDesktop ? String(localized: "Claude warns about every extension file.") : nil
  }
}
