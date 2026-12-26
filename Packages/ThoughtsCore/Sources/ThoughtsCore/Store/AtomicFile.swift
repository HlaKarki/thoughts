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

  struct Renaming {
    typealias Call = (_ from: String, _ to: String) -> Int32

    var exclusive: Call = { renamex_np($0, $1, UInt32(RENAME_EXCL)) }
    var plain: Call = { rename($0, $1) }
  }

  @discardableResult
  static func write(
    _ data: Data, to url: URL, target: Target, renaming: Renaming = Renaming()
  ) throws -> FileVersion {
    try stage(for: url, target: target, renaming: renaming) { temp in
      try data.write(to: temp, options: .withoutOverwriting)
    }
  }

  static func stage(
    for url: URL, target: Target, renaming: Renaming = Renaming(), _ fill: (URL) throws -> Void
  ) throws -> FileVersion {
    let temp = url.deletingLastPathComponent()
      .appendingPathComponent(".\(url.lastPathComponent).tmp-\(UUID().uuidString)")
    do {
      try fill(temp)
      let handle = try FileHandle(forUpdating: temp)
      try handle.synchronize()
      try handle.close()
      let version = try info(at: temp).version
      try publish(temp, to: url, target: target, renaming: renaming)
      return version
    } catch let left as OnlyCopyLeft {
      throw left.cause
    } catch {
      try? FileManager.default.removeItem(at: temp)
      throw error
    }
  }

  private static func publish(
    _ temp: URL, to url: URL, target: Target, renaming: Renaming
  ) throws {
    switch target {
    case .new:
      if renaming.exclusive(temp.path, url.path) == 0 { return }
      switch errno {
      case EEXIST: throw AtomicFileError.exists
      case ENOTSUP: try claimNameThenRename(temp, to: url, renaming: renaming)
      default: throw posixError()
      }
    case .replacing(let expected):
      guard try info(at: url).version == expected else { throw AtomicFileError.changed }
      try replace(url, holding: expected, with: temp, renaming: renaming)
    }
  }

  private static func replace(
    _ url: URL, holding old: FileVersion, with temp: URL, renaming: Renaming
  ) throws {
    guard renaming.plain(temp.path, url.path) != 0 else { return }
    let refusal = posixError()
    if let current = try? info(at: url).version {
      if current == old || isThere(temp) { throw refusal }
      return
    }
    do {
      try FileManager.default.copyItem(at: temp, to: url)
    } catch {
      throw OnlyCopyLeft(cause: refusal)
    }
    try? FileManager.default.removeItem(at: temp)
  }

  private static func claimNameThenRename(
    _ temp: URL, to url: URL, renaming: Renaming
  ) throws {
    let claim = open(url.path, O_CREAT | O_EXCL | O_WRONLY, 0o600)
    guard claim >= 0 else {
      if errno == EEXIST { throw AtomicFileError.exists }
      throw posixError()
    }
    close(claim)
    guard renaming.plain(temp.path, url.path) != 0 else { return }
    let error = posixError()
    let arrivedSize = try? info(at: url).version.size
    if arrivedSize == 0 { unlink(url.path) }
    guard let arrivedSize, arrivedSize > 0 else { throw error }
  }

  private struct OnlyCopyLeft: Error {
    let cause: ThoughtsError
  }

  private static func isThere(_ url: URL) -> Bool {
    (try? info(at: url)) != nil
  }

  private static func posixError() -> ThoughtsError {
    .io(String(cString: strerror(errno)))
  }

  private static func date(_ time: timespec) -> Date {
    Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_nsec) / 1_000_000_000)
  }
}
