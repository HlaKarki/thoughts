import SwiftUI

final class PickerTextField: FocusableTextField {}

struct LabelPicker: View {
  @Bindable var list: ListModel
  @Bindable var picker: LabelPickerModel

  var body: some View {
    let items = picker.items
    let highlight = picker.highlight
    VStack(spacing: 6) {
      PopupSearchField(
        text: $picker.query, placeholder: String(localized: "Find or make a label"),
        isFocused: list.focus == .picker, onFocus: { list.fieldDidTakeFocus(.picker) },
        make: { PickerTextField() }
      )
      Group {
        if items.isEmpty {
          Text(verbatim: emptyText)
            .font(.system(size: 13))
            .foregroundStyle(
              Color(nsColor: picker.problem == nil ? .tertiaryLabelColor : .secondaryLabelColor)
            )
            .padding(.leading, PopupMetrics.textInset)
            .frame(maxWidth: .infinity, minHeight: PopupMetrics.rowHeight, alignment: .leading)
        } else {
          PopupRows(
            rowCount: items.count, highlight: highlight, follows: picker.followsHighlight
          ) {
            ForEach(Array(items.enumerated()), id: \.offset) { offset, item in
              row(item, highlighted: offset == highlight, offset: offset)
                .id(offset)
            }
          }
        }
      }
    }
    .padding(6)
    .popupCard()
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Labels")
  }

  private var emptyText: String {
    picker.problem?.message ?? String(localized: "Type a name to make a label")
  }

  private func row(_ item: PickerItem, highlighted: Bool, offset: Int) -> some View {
    Button {
      picker.point(at: offset)
      let staysOpen = NSApp.currentEvent?.modifierFlags.contains(.command) == true
      list.perform(staysOpen ? .pickerToggle : .pickerPick)
    } label: {
      HStack(spacing: 8) {
        check(item.state)
          .frame(width: PopupMetrics.checkSlot)
        Text(verbatim: title(of: item))
          .font(.system(size: 13))
          .foregroundStyle(Color(nsColor: .labelColor))
          .lineLimit(1)
        Spacer(minLength: 0)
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
    .accessibilityLabel(Text(verbatim: title(of: item)))
    .accessibilityValue(Text(verbatim: spoken(item.state)))
    .accessibilityAddTraits(highlighted ? .isSelected : [])
    .accessibilityAction(named: String(localized: "Pick and keep open")) {
      picker.point(at: offset)
      list.perform(.pickerToggle)
    }
  }

  private func title(of item: PickerItem) -> String {
    item.isMake ? String(localized: "Make label \u{201C}\(item.name)\u{201D}") : item.name
  }

  @ViewBuilder
  private func check(_ state: CheckState) -> some View {
    switch state {
    case .on:
      Image(systemName: "checkmark")
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(Color(nsColor: .labelColor))
    case .mixed:
      Image(systemName: "minus")
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
    case .off:
      Color.clear
    }
  }

  private func spoken(_ state: CheckState) -> String {
    switch state {
    case .on: String(localized: "Checked")
    case .mixed: String(localized: "On some thoughts")
    case .off: String(localized: "Not checked")
    }
  }
}
