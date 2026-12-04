import Darwin
import Foundation
import ThoughtsCore

enum MCPToken {
  static let fileName = "mcp-token"
  private static let length = 64

  static func load(from folder: URL) throws -> String {
    let file = folder.appendingPathComponent(fileName)
    do {
      if let token = try existing(at: file) { return token }
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      return try create(at: file)
    } catch {
      throw ThoughtsError.io("The token file can't be used: \(error.localizedDescription)")
    }
  }

  private static func existing(at file: URL) throws -> String? {
    guard FileManager.default.fileExists(atPath: file.path) else { return nil }
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    let token = try String(contentsOf: file, encoding: .utf8)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    if token.count == length { return token }
    try FileManager.default.removeItem(at: file)
    return nil
  }

  private static func create(at file: URL) throws -> String {
    let token = (0..<length / 2)
      .map { _ in String(format: "%02x", UInt8.random(in: .min ... .max)) }.joined()
    let staged = file.appendingPathExtension(UUID().uuidString)
    let descriptor = open(staged.path, O_CREAT | O_EXCL | O_WRONLY, 0o600)
    guard descriptor >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
    defer { unlink(staged.path) }
    let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    try handle.write(contentsOf: Data(token.utf8))
    if link(staged.path, file.path) == 0 { return token }
    guard errno == EEXIST else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
    return try String(contentsOf: file, encoding: .utf8)
  }
}
