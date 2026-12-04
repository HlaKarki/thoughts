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

  private var isOpen: Bool {
    if case .open = setup.action { return true }
    return false
  }

  private var available: Bool { !isOpen || model.openable.contains(setup.agent) }

  private var buttonTitle: LocalizedStringKey {
    switch setup.agent {
    case .claudeCode, .codex: "Copy command"
    case .cursor: "Add to Cursor"
    case .vsCode: "Add to VS Code"
    case .other: "Copy JSON"
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      SettingsRow(title: LocalizedStringKey(setup.agent.name)) {
        HStack(spacing: 8) {
          if !available {
            Text("Not installed")
              .font(.system(size: 13))
              .foregroundStyle(Color(nsColor: .secondaryLabelColor))
          }
          Button {
            if isOpen { model.openSetup(setup) } else { model.copySetup(setup) }
          } label: {
            if model.copied == setup.agent { Text("Copied") } else { Text(buttonTitle) }
          }
          .disabled(!available)
        }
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
}
