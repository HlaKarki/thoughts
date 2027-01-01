import AppKit
import SwiftUI
import ThoughtsCore

final class EditTextView: NSTextView {
  var onFocus: (() -> Void)?
  private let measuringLayout = NSLayoutManager()
  private let measuringContainer = NSTextContainer()

  static let font = NSFont.systemFont(ofSize: 13)
  static let lineSpacing: CGFloat = 2

  init() {
    let storage = NSTextStorage()
    let layout = NSLayoutManager()
    let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
    storage.addLayoutManager(layout)
    layout.addTextContainer(container)
    storage.addLayoutManager(measuringLayout)
    measuringLayout.addTextContainer(measuringContainer)
    measuringContainer.lineFragmentPadding = 0
    super.init(frame: .zero, textContainer: container)
    container.lineFragmentPadding = 0
    container.widthTracksTextView = true
    textContainerInset = .zero
    isHorizontallyResizable = false
    isVerticallyResizable = true
    autoresizingMask = .width
    maxSize = NSSize(
      width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    drawsBackground = false
    isRichText = false
    allowsUndo = true
    isAutomaticQuoteSubstitutionEnabled = false
    isAutomaticDashSubstitutionEnabled = false
    isAutomaticTextReplacementEnabled = false
    isAutomaticSpellingCorrectionEnabled = false
    font = Self.font
    textColor = .labelColor
    let style = NSMutableParagraphStyle()
    style.lineSpacing = Self.lineSpacing
    defaultParagraphStyle = style
    typingAttributes = [
      .font: Self.font, .foregroundColor: NSColor.labelColor, .paragraphStyle: style,
    ]
    setAccessibilityLabel(String(localized: "Edit thought"))
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  override func registerForDraggedTypes(_ newTypes: [NSPasteboard.PasteboardType]) {}

  func setText(_ text: String) {
    guard string != text else { return }
    dropTypingUndo()
    textStorage?.setAttributedString(
      NSAttributedString(string: text, attributes: typingAttributes))
  }

  func height(fitting width: CGFloat) -> CGFloat {
    measuringContainer.size = NSSize(width: width, height: .greatestFiniteMagnitude)
    measuringLayout.ensureLayout(for: measuringContainer)
    let used = measuringLayout.usedRect(for: measuringContainer).height
    let extra = measuringLayout.extraLineFragmentRect.maxY
    return max(ceil(max(used, extra)), 18)
  }

  override func viewWillMove(toWindow newWindow: NSWindow?) {
    if newWindow == nil { dropTypingUndo() }
    super.viewWillMove(toWindow: newWindow)
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    guard window != nil else { return }
    DispatchQueue.main.async { [weak self] in
      guard let self, let window = self.window else { return }
      window.makeFirstResponder(self)
      setSelectedRange(NSRange(location: (string as NSString).length, length: 0))
      scrollRangeToVisible(selectedRange())
    }
  }

  override func becomeFirstResponder() -> Bool {
    let accepted = super.becomeFirstResponder()
    if accepted { onFocus?() }
    return accepted
  }

  func claimFocus() {
    DispatchQueue.main.async { [weak self] in
      guard let self, let window, window.firstResponder !== self else { return }
      window.makeFirstResponder(self)
    }
  }

  override func keyDown(with event: NSEvent) {
    let isReturn = event.keyCode == 36 || event.keyCode == 76
    let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
    if isReturn, flags.contains(.shift), !flags.contains(.command) {
      insertText("\n", replacementRange: selectedRange())
      return
    }
    super.keyDown(with: event)
  }
}

final class EditScrollView: NSScrollView {
  let textView = EditTextView()

  init() {
    super.init(frame: .zero)
    drawsBackground = false
    borderType = .noBorder
    hasVerticalScroller = true
    autohidesScrollers = true
    scrollerStyle = .overlay
    verticalScrollElasticity = .none
    documentView = textView
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  override func scrollWheel(with event: NSEvent) {
    guard textView.frame.height > contentSize.height else {
      nextResponder?.scrollWheel(with: event)
      return
    }
    super.scrollWheel(with: event)
  }
}

struct EditField: NSViewRepresentable {
  @Binding var text: String
  let isFocused: Bool
  let maxHeight: CGFloat
  let onFocus: () -> Void

  func makeCoordinator() -> Coordinator {
    Coordinator(text: $text)
  }

  func makeNSView(context: Context) -> EditScrollView {
    let view = EditScrollView()
    view.textView.delegate = context.coordinator
    view.textView.setText(text)
    return view
  }

  func updateNSView(_ scroller: EditScrollView, context: Context) {
    let view = scroller.textView
    context.coordinator.text = $text
    view.onFocus = onFocus
    view.setText(text)
    if isFocused { view.claimFocus() }
  }

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: EditScrollView, context: Context)
    -> CGSize?
  {
    let width = proposal.width ?? 200
    return CGSize(width: width, height: min(nsView.textView.height(fitting: width), maxHeight))
  }

  final class Coordinator: NSObject, NSTextViewDelegate {
    var text: Binding<String>

    init(text: Binding<String>) {
      self.text = text
    }

    func textDidChange(_ notification: Notification) {
      guard let view = notification.object as? NSTextView else { return }
      text.wrappedValue = view.string
    }
  }
}

struct EditRow: View {
  let thought: Thought
  let time: String
  @Bindable var list: ListModel
  let maxHeight: CGFloat
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    RowFrame(time: time, selected: false) {
      VStack(alignment: .leading, spacing: 6) {
        if let picture { RowThumbnail(url: picture) }
        EditField(
          text: $list.editText, isFocused: list.focus == .edit, maxHeight: fieldHeight,
          onFocus: { list.fieldDidTakeFocus(.edit) }
        )
        .padding(.vertical, 1)
      }
    }
    .background { surface }
  }

  private static let shortestField: CGFloat = 54

  private var heightWithoutPicture: CGFloat { maxHeight - 18 }

  private var heightBelowPicture: CGFloat {
    heightWithoutPicture - ThumbnailLoader.maxSize.height - 6
  }

  private var picture: URL? {
    heightBelowPicture >= Self.shortestField ? thought.imageFileURL : nil
  }

  private var fieldHeight: CGFloat {
    max(picture == nil ? heightWithoutPicture : heightBelowPicture, Self.shortestField)
  }

  private var surface: some View {
    let accent = Color(nsColor: .controlAccentColor)
    let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
    return
      shape
      .fill(colorScheme == .dark ? Color(white: 0.165) : Color.white)
      .background { shape.stroke(accent.opacity(0.2), lineWidth: 8) }
      .overlay { shape.strokeBorder(accent, lineWidth: 1) }
  }
}
