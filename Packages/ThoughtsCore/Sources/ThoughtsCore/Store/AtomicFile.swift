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
    return diskInfo(info)
  }

  static func uncachedInfo(at url: URL) throws -> DiskInfo {
    try reading(url, info(of:))
  }

  static func read(_ url: URL) throws -> (data: Data, info: DiskInfo) {
    try reading(url) { handle in
      let info = try info(of: handle)
      return (try handle.readToEnd() ?? Data(), info)
    }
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
      try flush(temp)
      return try publish(temp, to: url, target: target, renaming: renaming)
    } catch let left as OnlyCopyLeft {
      throw left.cause
    } catch {
      try? FileManager.default.removeItem(at: temp)
      throw error
    }
  }

  private static func publish(
    _ temp: URL, to url: URL, target: Target, renaming: Renaming
  ) throws -> FileVersion {
    let staged = try uncachedInfo(at: temp).version
    switch target {
    case .new:
      if renaming.exclusive(temp.path, url.path) == 0 { return staged }
      switch errno {
      case EEXIST: throw AtomicFileError.exists
      case ENOTSUP:
        return try renameToUnusedName(temp, to: url, staged: staged, renaming: renaming)
      default: throw posixError()
      }
    case .replacing(let expected):
      guard try uncachedInfo(at: url).version == expected else { throw AtomicFileError.changed }
      return try replace(url, with: temp, staged: staged, renaming: renaming)
    }
  }

  private static func replace(
    _ url: URL, with temp: URL, staged: FileVersion, renaming: Renaming, isRetry: Bool = false
  ) throws -> FileVersion {
    guard renaming.plain(temp.path, url.path) != 0 else { return staged }
    let refusal = posixError()
    switch Result(catching: { try uncachedInfo(at: url).version }) {
    case .success(staged) where isGone(temp):
      return staged
    case .success:
      throw refusal
    case .failure(AtomicFileError.missing) where !isRetry:
      return try replace(url, with: temp, staged: staged, renaming: renaming, isRetry: true)
    case .failure:
      return try copy(temp, to: url, after: refusal)
    }
  }

  private static func copy(
    _ temp: URL, to url: URL, after refusal: ThoughtsError
  ) throws -> FileVersion {
    do {
      try create(url, holding: read(temp).data)
      let copied = try uncachedInfo(at: url).version
      try? FileManager.default.removeItem(at: temp)
      return copied
    } catch {
      throw OnlyCopyLeft(cause: refusal)
    }
  }

  private static func create(_ url: URL, holding data: Data) throws {
    let descriptor = open(url.path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0o666)
    guard descriptor >= 0 else { throw posixError() }
    let handle = FileHandle(fileDescriptor: descriptor)
    do {
      try handle.write(contentsOf: data)
      try handle.synchronize()
      try handle.close()
    } catch {
      try? handle.close()
      unlink(url.path)
      throw error
    }
  }

  private static func renameToUnusedName(
    _ temp: URL, to url: URL, staged: FileVersion, renaming: Renaming
  ) throws -> FileVersion {
    switch Result(catching: { try uncachedInfo(at: url) }) {
    case .success: throw AtomicFileError.exists
    case .failure(AtomicFileError.missing): break
    case .failure(let error): throw error
    }
    do {
      return try replace(url, with: temp, staged: staged, renaming: renaming)
    } catch let left as OnlyCopyLeft {
      throw left.cause
    }
  }

  private struct OnlyCopyLeft: Error {
    let cause: ThoughtsError
  }

  private static func isGone(_ url: URL) -> Bool {
    if case .failure(AtomicFileError.missing) = Result(catching: { try uncachedInfo(at: url) }) {
      return true
    }
    return false
  }

  private static func flush(_ url: URL) throws {
    let handle = try FileHandle(forUpdating: url)
    try handle.synchronize()
    try handle.close()
  }

  private static func reading<Value>(
    _ url: URL, _ body: (FileHandle) throws -> Value
  ) throws -> Value {
    var descriptor = open(url.path, O_RDONLY | O_CLOEXEC)
    if descriptor < 0, errno == ENOENT {
      refreshCachedName(of: url)
      descriptor = open(url.path, O_RDONLY | O_CLOEXEC)
    }
    guard descriptor >= 0 else { throw openError(url) }
    let handle = FileHandle(fileDescriptor: descriptor)
    defer { try? handle.close() }
    return try body(handle)
  }

  private static func refreshCachedName(of url: URL) {
    _ = try? info(at: url)
  }

  private static func info(of handle: FileHandle) throws -> DiskInfo {
    var info = stat()
    guard fstat(handle.fileDescriptor, &info) == 0 else { throw posixError() }
    return diskInfo(info)
  }

  private static func diskInfo(_ info: stat) -> DiskInfo {
    DiskInfo(
      version: FileVersion(modified: date(info.st_mtimespec), size: Int(info.st_size)),
      birth: date(info.st_birthtimespec)
    )
  }

  private static func openError(_ url: URL) -> Error {
    if errno == ENOENT { return AtomicFileError.missing }
    let cause = POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    let isDenied = cause.code == .EACCES || cause.code == .EPERM
    return CocoaError(
      isDenied ? .fileReadNoPermission : .fileReadUnknown,
      userInfo: [NSFilePathErrorKey: url.path, NSUnderlyingErrorKey: cause])
  }

  private static func posixError() -> ThoughtsError {
    .io(String(cString: strerror(errno)))
  }

  private static func date(_ time: timespec) -> Date {
    Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_nsec) / 1_000_000_000)
  }
}
