import SwiftUI

struct WatchedFoldersSection: View {
  let model: SettingsModel

  private var note: RowNote {
    model.watchedFolderNote.map(RowNote.warning)
      ?? .help(String(localized: "New images saved in these folders get the same offer."))
  }

  var body: some View {
    SettingsRow(title: "Watched folders", note: note) {
      Button("Add Folder…") { Task { await model.addWatchedFolder() } }
    }
    VStack(spacing: 0) {
      WatchedFolderRow(path: path(model.screenshotFolder)) {
        Text("Screenshot location")
          .font(.system(size: 12))
          .foregroundStyle(Color.helpGray)
          .dimmedWhenDisabled()
      }
      .accessibilityElement(children: .combine)
      ForEach(model.preferences.watchedFolders, id: \.self) { folder in
        WatchedFolderRow(path: path(folder)) {
          StopWatchingButton(path: path(folder)) { model.removeWatchedFolder(folder) }
        }
      }
    }
    .padding(.bottom, 6)
  }

  private func path(_ folder: URL) -> String {
    PathText.abbreviated(folder, home: model.home)
  }
}

struct WatchedFolderRow<Trailing: View>: View {
  let path: String
  @ViewBuilder let trailing: Trailing

  var body: some View {
    HStack(spacing: 8) {
      Group {
        Image(systemName: "folder.fill")
          .foregroundStyle(Color(nsColor: .systemGray))
          .accessibilityHidden(true)
        Text(verbatim: path)
          .foregroundStyle(Color(nsColor: .labelColor))
          .lineLimit(1)
          .truncationMode(.middle)
      }
      .dimmedWhenDisabled()
      Spacer(minLength: 8)
      trailing
    }
    .font(.system(size: 13))
    .padding(.horizontal, 12)
    .frame(height: 30)
  }
}

struct StopWatchingButton: View {
  let path: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: "minus.circle.fill")
        .font(.system(size: 14))
        .foregroundStyle(Color(nsColor: .systemGray))
        .frame(width: 20, height: 20)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .padding(.trailing, -3)
    .help("Stop watching")
    .accessibilityLabel("Stop watching \(path)")
  }
}
