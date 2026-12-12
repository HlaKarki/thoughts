import Observation
import SwiftUI
import ThoughtsCore

final class NameTextField: FocusableTextField {}

enum LabelNameMode: Equatable {
  case new
  case rename(String)
}

enum LabelNameResult: Equatable {
  case stay
  case done
  case edit(LabelEdit)
}

@MainActor
@Observable
final class LabelNameModel {
  let mode: LabelNameMode
  var text: String {
    didSet { if text != oldValue { armed = false } }
  }
  private(set) var armed = false

  @ObservationIgnored private let strip: LabelStripModel

  init(mode: LabelNameMode, strip: LabelStripModel) {
    self.mode = mode
    self.strip = strip
    if case .rename(let from) = mode { text = from } else { text = "" }
  }

  var problem: LabelProblem? {
    text.isEmpty ? nil : LabelRules.problem(with: text)
  }

  var clash: String? {
    guard problem == nil, !text.isEmpty else { return nil }
    let wanted = LabelRules.key(text)
    if case .rename(let from) = mode, LabelRules.key(from) == wanted { return nil }
    return strip.names.first { LabelRules.key($0) == wanted }
  }

  var note: String? {
    if let problem { return problem.message }
    guard let clash else { return nil }
    switch mode {
    case .new: return String(localized: "\(clash) exists. Press ↵ to show it.")
    case .rename: return String(localized: "\(clash) exists. Press ↵ to merge.")
    }
  }

  func submit() -> LabelNameResult {
    guard !text.isEmpty, problem == nil else { return .stay }
    switch mode {
    case .new:
      if let clash {
        strip.choose(clash)
      } else {
        strip.add(text)
      }
      return .done
    case .rename(let from):
      if text == from { return .done }
      if clash != nil, !armed {
        armed = true
        return .stay
      }
      return .edit(.rename(from: from, to: clash ?? text))
    }
  }
}

struct LabelNameField: View {
  @Bindable var list: ListModel
  @Bindable var field: LabelNameModel

  var body: some View {
    VStack(spacing: 0) {
      LineField(
        text: $field.text, placeholder: placeholder,
        isFocused: list.focus == .name, onFocus: { list.fieldDidTakeFocus(.name) },
        make: { NameTextField() }
      )
      .padding(.horizontal, 14)
      .frame(height: 36)
      if let note = field.note {
        Rectangle().fill(Color(nsColor: .separatorColor)).frame(height: 1)
        Text(verbatim: note)
          .font(.system(size: 12))
          .foregroundStyle(Color(nsColor: .secondaryLabelColor))
          .lineLimit(2)
          .padding(.horizontal, 14)
          .padding(.vertical, 8)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .popupCard()
    .accessibilityElement(children: .contain)
    .accessibilityLabel(title)
  }

  private var placeholder: String {
    switch field.mode {
    case .new: String(localized: "Name the label")
    case .rename: String(localized: "New name")
    }
  }

  private var title: String {
    switch field.mode {
    case .new: String(localized: "New label")
    case .rename(let name): String(localized: "Rename \u{201C}\(name)\u{201D}")
    }
  }
}
