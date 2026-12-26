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
    VStack(alignment: .leading, spacing: 0) {
      SettingsRow(title: "Command line tool") {
        RowStatusText(status: .plain(status))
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
