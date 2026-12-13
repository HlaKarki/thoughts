import AppKit
import SwiftUI

final class LabelMenuTextField: FocusableTextField {}

struct LabelFilterMenu: View {
  @Bindable var list: ListModel
  @Bindable var menu: LabelMenuModel

  var body: some View {
    let items = menu.items
    let highlight = menu.highlight
    VStack(spacing: 0) {
      LineField(
        text: $menu.query, placeholder: String(localized: "Find a label"),
        isFocused: list.focus == .labelMenu, onFocus: { list.fieldDidTakeFocus(.labelMenu) },
        make: { LabelMenuTextField() }
      )
      .padding(.horizontal, 14)
      .frame(height: 36)
      Rectangle().fill(Color(nsColor: .separatorColor)).frame(height: 1)
      Group {
        if items.isEmpty {
          Text("No label matches")
            .font(.system(size: 13))
            .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: PopupMetrics.rowHeight, alignment: .leading)
        } else {
          PopupRows(rowCount: items.count, highlight: highlight) {
            ForEach(Array(items.enumerated()), id: \.offset) { offset, item in
              row(item, highlighted: offset == highlight, offset: offset)
                .id(offset)
            }
          }
        }
      }
      .padding(6)
    }
    .popupCard()
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Label filter")
    .onAppear {
      LabelAnnouncement.post(LabelAnnouncement.opened(count: items.count))
    }
    .onChange(of: highlight) { _, next in
      if items.indices.contains(next) {
        LabelAnnouncement.post(
          LabelAnnouncement.highlighted(
            name: items[next].name, count: items[next].count, isChecked: items[next].isSelected))
      }
    }
  }

  private func row(_ item: LabelMenuItem, highlighted: Bool, offset: Int) -> some View {
    Button {
      menu.highlight = offset
      list.pickLabel(
        item.name, additive: NSApp.currentEvent?.modifierFlags.contains(.command) == true)
    } label: {
      HStack(spacing: 8) {
        Image(systemName: "checkmark")
          .font(.system(size: 11, weight: .semibold))
          .foregroundStyle(Color(nsColor: .labelColor))
          .opacity(item.isSelected ? 1 : 0)
          .frame(width: LabelPicker.checkSlot)
        Text(verbatim: item.name)
          .font(.system(size: 13))
          .foregroundStyle(Color(nsColor: .labelColor))
          .lineLimit(1)
        Spacer(minLength: 8)
        Text(verbatim: "\(item.count)")
          .font(.system(size: 12))
          .monospacedDigit()
          .foregroundStyle(Color(nsColor: .secondaryLabelColor))
      }
      .padding(.horizontal, 8)
      .frame(height: PopupMetrics.rowHeight)
      .background {
        if highlighted {
          RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(Color.primary.opacity(0.08))
        }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(verbatim: item.name))
    .accessibilityValue(Text(verbatim: spoken(item)))
    .accessibilityAddTraits(highlighted ? .isSelected : [])
    .accessibilityAction(named: String(localized: "Add to filter")) {
      list.pickLabel(item.name, additive: true)
    }
  }

  private func spoken(_ item: LabelMenuItem) -> String {
    let count = LabelAnnouncement.count(item.count)
    return item.isSelected ? "\(String(localized: "Checked")), \(count)" : count
  }
}
