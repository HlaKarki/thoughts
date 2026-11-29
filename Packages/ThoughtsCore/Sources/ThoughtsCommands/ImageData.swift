import ArgumentParser
import CoreGraphics
import Foundation
import ImageIO
import ThoughtsCore
import UniformTypeIdentifiers

enum ImageData {
  static let byteLimit = 20 * 1024 * 1024

  static func decode(_ text: String, named name: String) throws -> ImageInput {
    let encoded =
      text.hasPrefix("data:")
      ? text.split(separator: ",", maxSplits: 1).last.map(String.init) : text
    guard let encoded, encoded.utf8.count <= byteLimit / 3 * 4 + 4,
      let data = Data(base64Encoded: encoded, options: .ignoreUnknownCharacters)
    else {
      throw ValidationError("\(name) must be base64 and at most 20 MB")
    }
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      CGImageSourceGetCount(source) > 0, let identifier = CGImageSourceGetType(source),
      let type = UTType(identifier as String), type.conforms(to: .image),
      CGImageSourceCreateImageAtIndex(source, 0, nil) != nil
    else { throw ValidationError("\(name) is not an image") }
    return .data(data, type)
  }
}

enum ImagePreview {
  static let longestSide = 1568

  static func jpeg(of url: URL) -> Data? {
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: longestSide,
    ]
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
      let context = CGContext(
        data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return nil }
    let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    context.fill(bounds)
    context.draw(image, in: bounds)
    let data = NSMutableData()
    guard let flat = context.makeImage(),
      let destination = CGImageDestinationCreateWithData(
        data, UTType.jpeg.identifier as CFString, 1, nil)
    else { return nil }
    let quality = [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary
    CGImageDestinationAddImage(destination, flat, quality)
    return CGImageDestinationFinalize(destination) ? data as Data : nil
  }
}
