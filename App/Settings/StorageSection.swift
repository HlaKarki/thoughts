import SwiftUI

struct StorageSection: View {
  let model: SettingsModel

  private var note: RowNote {
    model.storageMissing
      ? .warning(String(localized: "Folder not found. Use Change… to point to it."))
      : .help(model.storageText)
  }

  var body: some View {
    SettingsRow(title: "Storage folder", note: note, keepsTwoLines: true) {
      Menu {
        StorageMenuItems(model: model)
      } label: {
        if model.isMoving {
          Text("Moving…")
        } else {
          HStack(spacing: 6) {
            Image(systemName: "folder.fill")
              .foregroundStyle(Color(nsColor: model.storageMissing ? .systemGray : .systemBlue))
            Text(verbatim: model.storageFolder.lastPathComponent)
          }
        }
      }
      .menuStyle(.button)
      .frame(maxWidth: 160, alignment: .trailing)
      .fixedSize(horizontal: false, vertical: true)
      .disabled(model.isMoving)
      .help(model.storageText)
      .accessibilityLabel("Storage folder")
      .accessibilityValue(model.isMoving ? String(localized: "Moving…") : model.storageText)
    }
    .lineLimit(1)
    .truncationMode(.middle)
  }
}

struct StorageMenuItems: View {
  let model: SettingsModel

  var body: some View {
    Toggle(isOn: .constant(true)) {
      Text(verbatim: model.storageFolder.lastPathComponent)
      Text(verbatim: model.storageText)
    }
    Divider()
    Button("Show in Finder") { model.showStorageInFinder() }
      .disabled(model.storageMissing)
    Button("Change…") { Task { await model.moveStorage() } }
  }
}
