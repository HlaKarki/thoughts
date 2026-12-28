import CoreGraphics

enum PreviewSize: String {
  case small
  case full

  var other: PreviewSize { self == .small ? .full : .small }
}

enum PreviewContent: Equatable, Sendable {
  case text
  case picture(CGSize)
  case unreadable
}

struct PreviewPlacement: Equatable {
  var frame: CGRect
  var layout: PreviewCardLayout
  var switches = false
}
