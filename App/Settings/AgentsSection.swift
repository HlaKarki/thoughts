import SwiftUI

struct AgentsSection: View {
  let model: SettingsModel

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("Agents can list, add, search and edit your thoughts through MCP.")
        .font(.system(size: 12))
        .lineSpacing(2)
        .foregroundStyle(Color.helpGray)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
      RowDivider()
      if model.isTranslocated {
        Text("Move Thoughts to your Applications folder and open it again to connect an agent.")
          .font(.system(size: 12))
          .lineSpacing(2)
          .foregroundStyle(Color.helpGray)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.horizontal, 12)
          .padding(.vertical, 12)
      } else {
        CommandLineRow(model: model)
        ForEach(model.setups, id: \.agent) { setup in
          RowDivider()
          AgentRow(model: model, setup: setup)
        }
      }
    }
  }
}

private struct CommandLineRow: View {
  let model: SettingsModel

  private var status: LocalizedStringKey {
    switch model.commandLine {
    case .ready: "thoughts is ready in Terminal"
    case .missing: "Not installed"
    case .other: "Another thoughts is installed"
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      SettingsRow(title: "Command line tool") {
        HStack(spacing: 8) {
          Text(status)
            .font(.system(size: 13))
            .foregroundStyle(Color(nsColor: .secondaryLabelColor))
          switch model.commandLine {
          case .ready:
            EmptyView()
          case .missing:
            Button("Install…") { Task { await model.installCommandLine() } }
              .disabled(model.isInstallingCommandLine)
          case .other:
            if model.commandLine.canReplace {
              Button("Replace…") { Task { await model.installCommandLine() } }
                .disabled(model.isInstallingCommandLine)
            }
          }
        }
      }
      if let error = model.commandLineError {
        Text(verbatim: error)
          .font(.system(size: 11))
          .foregroundStyle(Color(nsColor: .systemOrange))
          .fixedSize(horizontal: false, vertical: true)
          .padding(.horizontal, 12)
          .padding(.bottom, 10)
      }
    }
  }
}

private struct AgentRow: View {
  let model: SettingsModel
  let setup: AgentSetup

  private var isMissing: Bool { model.missing.contains(setup.agent) }

  private var isOutdated: Bool { model.outdated.contains(setup.agent) }

  private var available: Bool { !setup.action.needsApp || (!isMissing && !isOutdated) }

  private var buttonTitle: LocalizedStringKey {
    switch setup.agent {
    case .claudeCode, .codex, .openCode: "Copy command"
    case .claudeDesktop: "Add to Claude"
    case .cursor: "Add to Cursor"
    case .vsCode: "Add to VS Code"
    case .lmStudio: "Add to LM Studio"
    case .zed, .other: "Copy JSON"
    case .claudeDuet: "Copy path"
    }
  }

  private var status: String? {
    if isMissing { return String(localized: "Not installed") }
    guard isOutdated, let floor = setup.agent.minimumVersion else { return nil }
    return String(localized: "Needs \(setup.agent.name) \(floor) or later")
  }

  private var note: LocalizedStringKey? {
    switch setup.agent {
    case .claudeDesktop:
      "Claude warns about every extension added from a file: it gets access to everything on your computer, and Anthropic hasn't verified its developer. The Thoughts extension only lets Claude list, add, search and edit your thoughts."
    case .claudeDuet:
      "In Claude Duet, open Settings, This Mac, and add this folder. Claude Duet can read your thoughts but not change them."
    case .claudeCode, .codex, .cursor, .vsCode, .lmStudio, .zed, .openCode, .other:
      nil
    }
  }

  private var isOutOfDuetReach: Bool { setup.action == .folder && model.folderIsOutOfDuetReach }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      SettingsRow(title: LocalizedStringKey(setup.agent.name)) {
        HStack(spacing: 8) {
          if let status {
            Text(verbatim: status)
              .font(.system(size: 13))
              .foregroundStyle(Color(nsColor: .secondaryLabelColor))
          }
          if setup.action == .folder {
            Button("Show in Finder") { model.showStorageInFinder() }
          }
          Button {
            perform()
          } label: {
            if model.copied == setup.agent { Text("Copied") } else { Text(buttonTitle) }
          }
          .disabled(!available)
        }
      }
      if available, let note {
        Text(note)
          .font(.system(size: 12))
          .lineSpacing(2)
          .foregroundStyle(Color.helpGray)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.horizontal, 12)
          .padding(.bottom, isOutOfDuetReach ? 6 : 12)
      }
      if isOutOfDuetReach {
        Text(
          "Claude Duet can't read folders in iCloud Drive or Library. Move your thoughts folder in Storage first."
        )
        .font(.system(size: 11))
        .foregroundStyle(Color(nsColor: .systemOrange))
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
      }
      if model.openFailed == setup.agent {
        Text(verbatim: String(localized: "Couldn't open \(setup.agent.name)"))
          .font(.system(size: 11))
          .foregroundStyle(Color(nsColor: .systemOrange))
          .padding(.horizontal, 12)
          .padding(.bottom, 10)
      }
    }
  }

  private func perform() {
    switch setup.action {
    case .copy: model.copySetup(setup)
    case .open: model.openSetup(setup)
    case .install: Task { await model.installSetup(setup) }
    case .folder: model.copyStoragePath()
    }
  }
}
