import Foundation

struct MCPBundle: Equatable, Sendable {
  let helper: URL
  let serverName: String
  let version: String

  var fileName: String { "\(serverName).mcpb" }

  var archive: Data { StoredZip.archive(name: "manifest.json", contents: manifest) }

  var manifest: Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    encoder.keyEncodingStrategy = .convertToSnakeCase
    let server = Manifest.Server(
      type: "binary", entryPoint: helper.path,
      mcpConfig: Manifest.Command(command: helper.path, args: ["mcp"]))
    let manifest = Manifest(
      manifestVersion: "0.3", name: serverName,
      displayName: serverName.hasSuffix("-dev") ? "Thoughts Dev" : "Thoughts", version: version,
      description: "List, add, search, edit and delete your thoughts.",
      author: Manifest.Author(name: "Hla Htun"), server: server)
    return (try? encoder.encode(manifest)) ?? Data()
  }

  private struct Manifest: Encodable {
    struct Author: Encodable { let name: String }

    struct Command: Encodable {
      let command: String
      let args: [String]
    }

    struct Server: Encodable {
      let type: String
      let entryPoint: String
      let mcpConfig: Command
    }

    let manifestVersion: String
    let name: String
    let displayName: String
    let version: String
    let description: String
    let author: Author
    let server: Server
  }
}

enum StoredZip {
  private static let dosDate: UInt16 = 1 << 5 | 1

  static func archive(name: String, contents: Data) -> Data {
    let fileName = Data(name.utf8)
    let checksum = crc32(contents)
    let size = UInt32(contents.count)
    var zip = Data()
    zip.appendLittleEndian(UInt32(0x0403_4b50))
    appendEntryFields(to: &zip, checksum: checksum, size: size, nameLength: fileName.count)
    zip.appendLittleEndian(UInt16(0))
    zip.append(fileName)
    zip.append(contents)
    let directoryStart = UInt32(zip.count)
    zip.appendLittleEndian(UInt32(0x0201_4b50))
    zip.appendLittleEndian(UInt16(0x0314))
    appendEntryFields(to: &zip, checksum: checksum, size: size, nameLength: fileName.count)
    zip.appendLittleEndian(UInt16(0))
    zip.appendLittleEndian(UInt16(0))
    zip.appendLittleEndian(UInt16(0))
    zip.appendLittleEndian(UInt16(0))
    zip.appendLittleEndian(UInt32(0o100644) << 16)
    zip.appendLittleEndian(UInt32(0))
    zip.append(fileName)
    let directorySize = UInt32(zip.count) - directoryStart
    zip.appendLittleEndian(UInt32(0x0605_4b50))
    zip.appendLittleEndian(UInt16(0))
    zip.appendLittleEndian(UInt16(0))
    zip.appendLittleEndian(UInt16(1))
    zip.appendLittleEndian(UInt16(1))
    zip.appendLittleEndian(directorySize)
    zip.appendLittleEndian(directoryStart)
    zip.appendLittleEndian(UInt16(0))
    return zip
  }

  static func crc32(_ data: Data) -> UInt32 {
    var crc: UInt32 = 0xFFFF_FFFF
    for byte in data {
      crc ^= UInt32(byte)
      for _ in 0..<8 {
        crc = crc & 1 == 1 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1
      }
    }
    return ~crc
  }

  private static func appendEntryFields(
    to zip: inout Data, checksum: UInt32, size: UInt32, nameLength: Int
  ) {
    zip.appendLittleEndian(UInt16(20))
    zip.appendLittleEndian(UInt16(0x0800))
    zip.appendLittleEndian(UInt16(0))
    zip.appendLittleEndian(UInt16(0))
    zip.appendLittleEndian(dosDate)
    zip.appendLittleEndian(checksum)
    zip.appendLittleEndian(size)
    zip.appendLittleEndian(size)
    zip.appendLittleEndian(UInt16(nameLength))
  }
}

extension Data {
  fileprivate mutating func appendLittleEndian(_ value: some FixedWidthInteger) {
    Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
  }
}
