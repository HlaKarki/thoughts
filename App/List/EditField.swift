import AppKit
import SwiftUI
import ThoughtsCore

final class EditTextView: NSTextView {
  var onFocus: (() -> Void)?
  var scrollList: ((CGFloat) -> Void)?
  private var hasPlacedCaret = false
  private var hasStayedHidden = false

  static let font = NSFont.systemFont(ofSize: 13)
  static let lineSpacing: CGFloat = 2

  init() {
    let storage = NSTextStorage()
    let layout = NSLayoutManager()
    let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
    storage.addLayoutManager(layout)
    layout.addTextContainer(container)
    super.init(frame: .zero, textContainer: container)
    container.lineFragmentPadding = 0
    container.widthTracksTextView = true
    textContainerInset = .zero
    isHorizontallyResizable = false
    isVerticallyResizable = false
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
    guard let layout = layoutManager, let container = textContainer else { return 18 }
    container.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
    layout.ensureLayout(for: container)
    let used = layout.usedRect(for: container).height
    let extra = layout.extraLineFragmentRect.maxY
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
      guard !hasPlacedCaret else { return }
      hasPlacedCaret = true
      setSelectedRange(NSRange(location: (string as NSString).length, length: 0))
    }
  }

  override func setFrameSize(_ size: NSSize) {
    let resized = size.height != frame.height
    super.setFrameSize(size)
    if resized { followCaret() }
  }

  private func followCaret() {
    DispatchQueue.main.async { [weak self] in
      guard let self, let window, window.firstResponder === self, selectedRange().length == 0
      else { return }
      _ = scrollToVisible(caretLine)
    }
  }

  private var caretLine: NSRect {
    guard let layout = layoutManager else { return bounds }
    let caret = selectedRange().location
    let endsOnAnEmptyLine = layout.extraLineFragmentTextContainer != nil
    guard layout.numberOfGlyphs > 0, caret < (string as NSString).length || !endsOnAnEmptyLine
    else { return layout.extraLineFragmentRect }
    let glyph = min(layout.glyphIndexForCharacter(at: caret), layout.numberOfGlyphs - 1)
    return layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
  }

  override func scrollToVisible(_ rect: NSRect) -> Bool {
    guard let scrollList, let scroller = enclosingScrollView, let content = scroller.documentView
    else { return super.scrollToVisible(rect) }
    guard rect.height > 0, rect.minY < bounds.maxY else { return false }
    let shown = scroller.documentVisibleRect
    let wanted = convert(rect, to: content)
    let end = content.bounds.height - shown.height
    let lowest = min(wanted.maxY + ThoughtListView.fadeHeight - shown.height, end)
    let offset = min(max(shown.minY, lowest), wanted.minY)
    guard offset != shown.minY else { return false }
    scrollList(offset)
    return true
  }

  override func becomeFirstResponder() -> Bool {
    let accepted = super.becomeFirstResponder()
    if accepted { onFocus?() }
    return accepted
  }

  override func resignFirstResponder() -> Bool {
    if isHiddenOrHasHiddenAncestor, !hasStayedHidden { return false }
    return super.resignFirstResponder()
  }

  override func viewDidHide() {
    super.viewDidHide()
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      hasStayedHidden = isHiddenOrHasHiddenAncestor
    }
  }

  override func viewDidUnhide() {
    super.viewDidUnhide()
    hasStayedHidden = false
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
    let caret = selectedRange()
    super.keyDown(with: event)
    if selectedRange() != caret { followCaret() }
  }
}

struct EditField: NSViewRepresentable {
  @Binding var text: String
  let isFocused: Bool
  let onFocus: () -> Void
  let scrollList: (CGFloat) -> Void

  func makeCoordinator() -> Coordinator {
    Coordinator(text: $text)
  }

  func makeNSView(context: Context) -> EditTextView {
    let view = EditTextView()
    view.delegate = context.coordinator
    view.setText(text)
    return view
  }

  func updateNSView(_ view: EditTextView, context: Context) {
    context.coordinator.text = $text
    view.onFocus = onFocus
    view.scrollList = scrollList
    view.setText(text)
    if isFocused { view.claimFocus() }
  }

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: EditTextView, context: Context)
    -> CGSize?
  {
    let width = proposal.width ?? 200
    return CGSize(width: width, height: nsView.height(fitting: width))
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
  let scrollList: (CGFloat) -> Void
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    RowFrame(time: time, selected: false) {
      VStack(alignment: .leading, spacing: 6) {
        if let url = thought.imageFileURL { RowThumbnail(url: url) }
        EditField(
          text: $list.editText, isFocused: list.focus == .edit,
          onFocus: { list.fieldDidTakeFocus(.edit) }, scrollList: scrollList
        )
        .padding(.vertical, 1)
      }
    }
    .background { surface }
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
