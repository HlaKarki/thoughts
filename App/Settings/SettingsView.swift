import KeyboardShortcuts
import SwiftUI
import ThoughtsCore

struct SettingsView: View {
  static let width: CGFloat = 520

  let model: SettingsModel
  let onContentHeight: @MainActor (CGFloat) -> Void
  @State private var showsAgents = false
  @Environment(\.colorScheme) private var colorScheme

  private var failure: SettingsFailure? { model.failureToShow(sheetIsOpen: showsAgents) }

  private var showsFailure: Binding<Bool> {
    Binding(get: { failure != nil }, set: { if !$0 { model.dismissFailure() } })
  }

  var body: some View {
    ScrollView {
      SettingsPage(model: model, showsAgents: $showsAgents)
        .frame(width: Self.width)
        .onGeometryChange(for: CGFloat.self) {
          $0.size.height
        } action: {
          onContentHeight($0)
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    }
    .scrollBounceBehavior(.basedOnSize)
    .background(Palette(scheme: colorScheme).settingsWindow)
    .sheet(isPresented: $showsAgents) {
      AgentsSheet(model: model).presentationPreventsAppTermination(false)
    }
    .alert(failure?.title ?? "", isPresented: showsFailure, presenting: failure) { _ in
      Button("OK") {}
    } message: {
      Text(verbatim: $0.message)
    }
  }
}

struct SettingsPage: View {
  let model: SettingsModel
  @Binding var showsAgents: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 24) {
      SettingsGroup(title: "Shortcuts") { KeysSettings(model: model) }
      SettingsGroup(title: "Capture") { SavingSettings(model: model) }
      SettingsGroup(title: "Storage") { StorageSection(model: model) }
      SettingsGroup(title: "General") { PanelSettings(model: model) }
      SettingsGroup(title: "Agents") { AgentsSection(model: model, showsAgents: $showsAgents) }
    }
    .padding(.horizontal, 22)
    .padding(.top, 8)
    .padding(.bottom, 22)
  }
}

struct SettingsGroup<Content: View>: View {
  let title: LocalizedStringKey
  @ViewBuilder let content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title)
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(Color(nsColor: .labelColor))
        .padding(.leading, 4)
        .accessibilityAddTraits(.isHeader)
      SettingsCard { content }
    }
  }
}

struct SettingsCard<Content: View>: View {
  @Environment(\.colorScheme) private var colorScheme

  @ViewBuilder let content: Content

  var body: some View {
    VStack(spacing: 0) { content }
      .background(
        Palette(scheme: colorScheme).group,
        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
      )
  }
}

struct KeysSettings: View {
  @Bindable private var preferences: Preferences

  init(model: SettingsModel) {
    preferences = model.preferences
  }

  var body: some View {
    ShortcutRow(title: "Summon key", name: .summon)
    RowDivider()
    SettingsRow(title: "Capture gesture") {
      MethodPicker(selection: $preferences.captureMethod)
        .frame(width: ShortcutRow.fieldWidth, alignment: .trailing)
    }
    if preferences.captureMethod == .shortcut {
      RowDivider()
      ShortcutRow(title: "Shortcut", name: .capture)
    }
  }
}

struct ShortcutRow: View {
  static let fieldWidth: CGFloat = 170

  let title: LocalizedStringKey
  let name: KeyboardShortcuts.Name

  var body: some View {
    SettingsRow(title: title) {
      ShortcutRecorder(for: name).frame(width: Self.fieldWidth).accessibilityLabel(title)
    }
  }
}

struct SavingSettings: View {
  let model: SettingsModel
  @Bindable private var preferences: Preferences

  init(model: SettingsModel) {
    self.model = model
    preferences = model.preferences
  }

  var body: some View {
    SettingsRow(
      title: "Offer to keep copied images",
      note: .help(String(localized: "A small offer appears when you copy an image."))
    ) {
      SettingsSwitch(title: "Offer to keep copied images", isOn: $preferences.offersEnabled)
    }
    RowDivider()
    ClipboardAccessRow(model: model).disabled(!preferences.offersEnabled)
    RowDivider()
    WatchedFoldersSection(model: model).disabled(!preferences.offersEnabled)
    RowDivider()
    SettingsRow(title: "Play a sound when a thought is saved") {
      SettingsSwitch(
        title: "Play a sound when a thought is saved", isOn: $preferences.soundEnabled)
    }
  }
}

struct PanelSettings: View {
  let model: SettingsModel
  @Bindable private var preferences: Preferences

  init(model: SettingsModel) {
    self.model = model
    preferences = model.preferences
  }

  private var needsApproval: Bool { model.loginStatus == .requiresApproval }

  var body: some View {
    SettingsRow(
      title: "Show Thoughts in the menu bar",
      note: MenuBarCopy.settingsExplanation(iconShown: preferences.showsMenuBarIcon)
        .map(RowNote.help),
      keepsTwoLines: true
    ) {
      SettingsSwitch(title: "Show Thoughts in the menu bar", isOn: $preferences.showsMenuBarIcon)
    }
    RowDivider()
    SettingsRow(
      title: "Open at login",
      note: needsApproval ? .help(String(localized: "macOS needs your approval first.")) : nil,
      keepsTwoLines: true
    ) {
      if needsApproval {
        Button("Open Login Items") { model.openLoginSettings() }
      }
      SettingsSwitch(
        title: "Open at login",
        isOn: Binding(get: { model.loginIsOn }, set: { model.setLogin($0) }))
    }
  }
}
