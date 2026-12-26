import Darwin
import Foundation

enum AtomicFileError: Error {
  case exists
  case changed
  case missing
}

struct DiskInfo {
  let version: FileVersion
  let birth: Date
}

enum AtomicFile {
  enum Target {
    case new
    case replacing(FileVersion)
  }

  static func info(at url: URL) throws -> DiskInfo {
    var info = stat()
    guard stat(url.path, &info) == 0 else {
      if errno == ENOENT { throw AtomicFileError.missing }
      throw posixError()
    }
    return DiskInfo(
      version: FileVersion(modified: date(info.st_mtimespec), size: Int(info.st_size)),
      birth: date(info.st_birthtimespec)
    )
  }

  typealias ExclusiveRename = (_ from: String, _ to: String) -> Int32

  @discardableResult
  static func write(
    _ data: Data, to url: URL, target: Target,
    exclusiveRename: ExclusiveRename = renameExclusively
  ) throws -> FileVersion {
    try stage(for: url, target: target, exclusiveRename: exclusiveRename) { temp in
      try data.write(to: temp, options: .withoutOverwriting)
    }
  }

  static func stage(
    for url: URL, target: Target,
    exclusiveRename: ExclusiveRename = renameExclusively,
    _ fill: (URL) throws -> Void
  ) throws -> FileVersion {
    let temp = url.deletingLastPathComponent()
      .appendingPathComponent(".\(url.lastPathComponent).tmp-\(UUID().uuidString)")
    do {
      try fill(temp)
      let handle = try FileHandle(forUpdating: temp)
      try handle.synchronize()
      try handle.close()
      let version = try info(at: temp).version
      try publish(temp, to: url, target: target, exclusiveRename: exclusiveRename)
      return version
    } catch {
      try? FileManager.default.removeItem(at: temp)
      throw error
    }
  }

  static func renameExclusively(from: String, to: String) -> Int32 {
    renamex_np(from, to, UInt32(RENAME_EXCL))
  }

  private static func publish(
    _ temp: URL, to url: URL, target: Target, exclusiveRename: ExclusiveRename
  ) throws {
    switch target {
    case .new:
      if exclusiveRename(temp.path, url.path) == 0 { return }
      switch errno {
      case EEXIST: throw AtomicFileError.exists
      case ENOTSUP: try claimNameThenRename(temp, to: url)
      default: throw posixError()
      }
    case .replacing(let expected):
      guard try info(at: url).version == expected else { throw AtomicFileError.changed }
      guard rename(temp.path, url.path) == 0 else { throw posixError() }
    }
  }

  private static func claimNameThenRename(_ temp: URL, to url: URL) throws {
    let claim = open(url.path, O_CREAT | O_EXCL | O_WRONLY, 0o600)
    guard claim >= 0 else {
      if errno == EEXIST { throw AtomicFileError.exists }
      throw posixError()
    }
    close(claim)
    guard rename(temp.path, url.path) == 0 else {
      let error = posixError()
      unlink(url.path)
      throw error
    }
  }

  private static func posixError() -> ThoughtsError {
    .io(String(cString: strerror(errno)))
  }

  private static func date(_ time: timespec) -> Date {
    Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_nsec) / 1_000_000_000)
  }
}
