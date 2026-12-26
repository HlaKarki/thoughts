import SwiftUI

struct AgentsSection: View {
  let model: SettingsModel
  @Binding var showsAgents: Bool

  var body: some View {
    if model.isTranslocated {
      SettingsRow(
        title: "Connect an agent",
        note: .help(String(localized: "Move Thoughts to Applications, then open it again."))
      ) {}
    } else {
      SettingsRow(
        title: "Connect an agent",
        note: .help(String(localized: "Let Claude, Codex, Cursor and others use your thoughts."))
      ) {
        Button("Choose…") {
          model.refreshAgents()
          showsAgents = true
        }
        .accessibilityLabel("Choose an agent")
      }
      RowDivider()
      CommandLineRow(model: model)
    }
  }
}

private struct CommandLineRow: View {
  let model: SettingsModel

  private var status: String {
    switch model.commandLine {
    case .ready: String(localized: "thoughts is ready in Terminal")
    case .missing: String(localized: "Not installed")
    case .other: String(localized: "Another thoughts is installed")
    }
  }

  var body: some View {
    SettingsRow(title: "Command line tool") {
      RowStatusText(status: .plain(status))
      switch model.commandLine {
      case .ready:
        EmptyView()
      case .missing:
        installButton("Install…", spoken: "Install command line tool")
      case .other:
        if model.commandLine.canReplace {
          installButton("Replace…", spoken: "Replace command line tool")
        }
      }
    }
  }

  private func installButton(_ title: LocalizedStringKey, spoken: LocalizedStringKey) -> some View {
    Button(title) { Task { await model.installCommandLine() } }
      .disabled(model.isInstallingCommandLine)
      .accessibilityLabel(spoken)
  }
}
