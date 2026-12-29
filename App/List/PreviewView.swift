import ImageIO
import SwiftUI
import ThoughtsCore

extension Thought {
  var imageFileURL: URL? {
    guard case .image(let fileName, _) = content else { return nil }
    return file.deletingLastPathComponent().appendingPathComponent(fileName)
  }
}

enum PreviewImageLoader {
  static let maxPixel: CGFloat = 1400
  static let sharpestScale: CGFloat = 2

  static func load(_ url: URL, maxPixel: CGFloat) async -> CGImage? {
    await Task.detached(priority: .userInitiated) { decode(url, maxPixel: maxPixel) }.value
  }

  @Sendable
  static func realSize(of url: URL) async -> CGSize? {
    await Task.detached(priority: .userInitiated) {
      guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
        let pixels = ImagePixels(of: source)
      else { return nil }
      return CGSize(
        width: pixels.size.width / pixels.perPoint, height: pixels.size.height / pixels.perPoint)
    }.value
  }

  static func decode(_ url: URL, maxPixel: CGFloat = maxPixel) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: maxPixel,
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
  }
}

struct PreviewHost: View {
  var thought: Thought?
  var layout = PreviewCardLayout.full
  var size: CGSize?
  var switchableSize: PreviewSize?
  var onSwitch: @MainActor () -> Void = {}
  var onImage: @MainActor (URL) -> Void = { _ in }

  var body: some View {
    Group {
      if let thought {
        PreviewCard(
          thought: thought, layout: layout, switchableSize: switchableSize, onSwitch: onSwitch,
          onImage: onImage)
      }
    }
    .frame(width: size?.width, height: size?.height, alignment: .top)
  }
}

private struct PreviewCard: View {
  let thought: Thought
  let layout: PreviewCardLayout
  let switchableSize: PreviewSize?
  let onSwitch: @MainActor () -> Void
  let onImage: @MainActor (URL) -> Void
  @State private var loaded: Loaded?

  private struct Loaded {
    let url: URL
    let image: CGImage
  }

  private struct Load: Equatable {
    let url: URL?
    let maxPixel: CGFloat
  }

  var body: some View {
    PreviewView(
      thought: thought, image: image, layout: layout, switchableSize: switchableSize,
      onSwitch: onSwitch
    )
    .task(id: Load(url: thought.imageFileURL, maxPixel: layout.maxPixel)) {
      await load(thought.imageFileURL)
    }
  }

  private var image: CGImage? {
    loaded?.url == thought.imageFileURL ? loaded?.image : nil
  }

  private func load(_ url: URL?) async {
    if url != loaded?.url { loaded = nil }
    guard let url else { return }
    let image = await PreviewImageLoader.load(url, maxPixel: layout.maxPixel)
    guard !Task.isCancelled else { return }
    loaded = image.map { Loaded(url: url, image: $0) }
    if image != nil { onImage(url) }
  }
}

struct PreviewCardLayout: Equatable {
  static let fullWidth: CGFloat = 620
  static let minimumWidth: CGFloat = 336
  static let padding: CGFloat = 12
  static let area = CGSize(width: 596, height: 372)
  static let full = PreviewCardLayout(width: fullWidth)
  static let narrowest = PreviewCardLayout(width: minimumWidth)

  var width: CGFloat
  var mediaHeight: CGFloat
  var picture: CGSize?

  init(width: CGFloat) {
    self.width = width
    let media = width - 2 * Self.padding
    mediaHeight = (Self.area.height * media / Self.area.width).rounded()
  }

  var mediaWidth: CGFloat { width - 2 * Self.padding }

  var maxPixel: CGFloat {
    guard let picture else { return PreviewImageLoader.maxPixel }
    return (max(picture.width, picture.height) * PreviewImageLoader.sharpestScale).rounded(.up)
  }
}

struct PreviewView: View {
  let thought: Thought
  let image: CGImage?
  var layout = PreviewCardLayout.full
  var switchableSize: PreviewSize?
  var onSwitch: @MainActor () -> Void = {}
  @Environment(\.colorScheme) private var colorScheme

  static let labelWidth: CGFloat = 74

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      media
        .contentShape(Rectangle())
        .onTapGesture { onSwitch() }
      VStack(alignment: .leading, spacing: 10) {
        if let note {
          Text(verbatim: note)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(Color(nsColor: .labelColor))
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(minHeight: 20, alignment: .leading)
        }
        VStack(alignment: .leading, spacing: 3) {
          ForEach(Array(details.enumerated()), id: \.offset) { _, detail in
            HStack(alignment: .top, spacing: 0) {
              Text(detail.label)
                .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                .frame(width: Self.labelWidth, alignment: .leading)
              Text(verbatim: detail.value)
                .foregroundStyle(Color(nsColor: .labelColor))
                .lineLimit(2)
                .truncationMode(.middle)
                .textSelection(.disabled)
            }
            .font(.system(size: 12))
            .frame(minHeight: 17, alignment: .topLeading)
          }
        }
      }
      .padding(.horizontal, 6)
      .padding(.top, 18)
      ViewThatFits(in: .horizontal) {
        hints(showsOriginal: SourceOpener.canOpen(thought.source))
        hints(showsOriginal: false)
      }
      .frame(maxWidth: .infinity, alignment: .trailing)
      .padding(.top, 10)
      .padding(.horizontal, 2)
    }
    .padding(PreviewCardLayout.padding)
    .padding(.bottom, 2)
    .frame(width: layout.width)
    .background(
      colorScheme == .dark ? Color(white: 0.12) : Color.white,
      in: RoundedRectangle(cornerRadius: 16, style: .continuous)
    )
    .overlay {
      RoundedRectangle(cornerRadius: 16, style: .continuous)
        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
    }
    .fixedSize(horizontal: false, vertical: true)
  }

  private func hints(showsOriginal: Bool) -> some View {
    HStack(spacing: 14) {
      if let switchableSize {
        let name: LocalizedStringKey = switchableSize == .small ? "Full size" : "Small size"
        Button(action: onSwitch) {
          KeyHint(label: name, key: "⇧Space")
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
      }
      if showsOriginal {
        KeyHint(label: "Open original", key: "⌘O")
      }
      KeyHint(label: "Copy", key: "⌘C")
      KeyHint(label: "Close", key: "Space")
    }
  }

  @ViewBuilder
  private var media: some View {
    switch thought.content {
    case .text(let text):
      ScrollView {
        Text(verbatim: text)
          .font(.system(size: 15))
          .lineSpacing(3)
          .foregroundStyle(Color(nsColor: .labelColor))
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(14)
      }
      .frame(width: layout.mediaWidth)
      .frame(maxHeight: layout.mediaHeight)
      .fixedSize(horizontal: false, vertical: true)
      .background(
        Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    case .image:
      ZStack {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .fill(Color.primary.opacity(0.04))
        if let image {
          Image(decorative: image, scale: 1)
            .resizable()
            .scaledToFit()
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .frame(maxWidth: layout.picture?.width, maxHeight: layout.picture?.height)
        }
      }
      .frame(width: layout.mediaWidth, height: layout.mediaHeight)
      .overlay {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
      }
    }
  }

  private var note: String? {
    guard case .image(_, let note) = thought.content, !note.isEmpty else { return nil }
    return note
  }

  private struct Detail {
    let label: LocalizedStringKey
    let value: String
  }

  private var details: [Detail] {
    var rows: [Detail] = []
    if let from = Self.from(thought.source) {
      rows.append(Detail(label: "From", value: from))
    }
    rows.append(Detail(label: "Saved", value: Self.time(thought.created)))
    if let done = thought.done {
      rows.append(Detail(label: "Done", value: Self.time(done)))
    }
    let file = thought.imageFileURL ?? thought.file
    rows.append(Detail(label: "File", value: (file.path as NSString).abbreviatingWithTildeInPath))
    return rows
  }

  static func from(_ source: Source?) -> String? {
    guard let source else { return nil }
    let parts = [source.app, source.title ?? source.window]
      .compactMap { $0 }
      .filter { !$0.isEmpty }
    if !parts.isEmpty { return parts.joined(separator: ", ") }
    if let url = source.url { return url.absoluteString }
    if let file = source.file, !file.isEmpty {
      return (file as NSString).abbreviatingWithTildeInPath
    }
    return nil
  }

  static func time(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.dateStyle = .long
    formatter.timeStyle = .short
    formatter.doesRelativeDateFormatting = true
    return formatter.string(from: date)
  }
}
