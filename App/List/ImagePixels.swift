import Foundation
import ImageIO

struct ImagePixels {
  let size: CGSize
  let perPoint: CGFloat

  init?(of source: CGImageSource) {
    guard
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
      let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
      width > 0, height > 0
    else { return nil }
    let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
    let isTurned = (5...8).contains(orientation)
    size = isTurned ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    let resolution = (properties[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue ?? 72
    perPoint = min(max((resolution / 72).rounded(), 1), 2)
  }
}
