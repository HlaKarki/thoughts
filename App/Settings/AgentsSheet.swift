import SwiftUI

struct AgentsSheet: View {
  let model: SettingsModel
  @State private var setupsWhenOpened: [AgentSetup]
  @State private var showsDuetNote = false
  @State private var holdsDuetNote = false
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.dismiss) private var dismiss

  init(model: SettingsModel) {
    self.model = model
    _setupsWhenOpened = State(initialValue: model.setups)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 3) {
        Text("Connect an agent")
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(Color(nsColor: .labelColor))
          .accessibilityAddTraits(.isHeader)
        Text("Agents can list, add, search, edit and delete your thoughts.")
          .font(.system(size: 12))
          .foregroundStyle(Color.helpGray)
      }
      SettingsCard {
        ForEach(setupsWhenOpened, id: \.agent) { setup in
          VStack(spacing: 0) {
            if setup.agent != setupsWhenOpened.first?.agent { RowDivider() }
            AgentRow(
              model: model, setup: setup, showsDuetNote: $showsDuetNote,
              holdsDuetNote: holdsDuetNote)
          }
        }
      }
      HStack {
        Spacer()
        Button {
          dismiss()
        } label: {
          Text("Done").frame(minWidth: 48)
        }
        .keyboardShortcut(.defaultAction)
      }
    }
    .padding(20)
    .frame(width: 440)
    .background(Palette(scheme: colorScheme).settingsWindow)
    .background {
      Button("", action: closeNoteThenSheet)
        .keyboardShortcut(.cancelAction)
        .focusable(false)
        .opacity(0)
        .accessibilityHidden(true)
    }
    .onReceive(
      NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)
    ) { _ in
      holdsDuetNote = showsDuetNote
    }
    .onReceive(
      NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
    ) { _ in
      holdsDuetNote = false
    }
  }

  private func closeNoteThenSheet() {
    if showsDuetNote { showsDuetNote = false } else { dismiss() }
  }
}

private struct AgentRow: View {
  let model: SettingsModel
  let setup: AgentSetup
  @Binding var showsDuetNote: Bool
  let holdsDuetNote: Bool

  private var agent: Agent { setup.agent }

  private var isCopied: Bool { model.copied == agent }

  private var note: Binding<Bool> {
    setup.action == .folder ? $showsDuetNote : .constant(false)
  }

  var body: some View {
    let content = AgentRowContent(
      setup: setup, isMissing: model.missing.contains(agent),
      isOutdated: model.outdated.contains(agent), openFailed: model.openFailed == agent,
      isOutOfReach: model.folderIsOutOfDuetReach)
    SettingsRow(
      title: LocalizedStringKey(agent.name), note: content.note, base: RowHeight.sheet
    ) {
      if let status = content.status { RowStatusText(status: status) }
      if let title = content.button {
        Button(action: perform) { AgentButtonLabel(title: title, isCopied: isCopied) }
          .accessibilityLabel(isCopied ? Text("Copied") : Text(verbatim: agent.spokenButtonTitle))
          .popover(isPresented: note, arrowEdge: .bottom) {
            DuetNote(model: model).interactiveDismissDisabled(holdsDuetNote)
          }
      }
    }
  }

  private func perform() {
    switch setup.action {
    case .copy: model.copySetup(setup)
    case .open: model.openSetup(setup)
    case .install: Task { await model.installSetup(setup) }
    case .folder:
      model.copyStoragePath()
      showsDuetNote = true
    }
  }
}

struct AgentButtonLabel: View {
  let title: String
  let isCopied: Bool

  var body: some View {
    ZStack {
      Text(verbatim: title).opacity(isCopied ? 0 : 1)
      Text("Copied").opacity(isCopied ? 1 : 0)
    }
  }
}

struct DuetNote: View {
  let model: SettingsModel

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Now add it in Claude Duet")
        .font(.system(size: 12, weight: .semibold))
      Text(
        "Open Settings, This Mac, and add this folder. Claude Duet can read your thoughts but not change them."
      )
      .font(.system(size: 12))
      .fixedSize(horizontal: false, vertical: true)
      Button("Show in Finder") { model.showStorageInFinder() }
        .buttonStyle(.link)
    }
    .padding(14)
    .frame(width: 300, alignment: .leading)
  }
}
