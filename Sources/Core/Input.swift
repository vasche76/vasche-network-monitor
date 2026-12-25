import Darwin
import Foundation

enum Input {
  // Collectors may atomically replace the file. Always read one bounded, regular file.
  static func read(_ url: URL) throws -> Snapshot {
    guard url.isFileURL else { throw InputError.unavailable }
    let fd = Darwin.open(url.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
    guard fd >= 0 else { throw InputError.unavailable }
    defer { Darwin.close(fd) }
    var status = stat()
    guard fstat(fd, &status) == 0, (status.st_mode & S_IFMT) == S_IFREG else {
      throw InputError.unavailable
    }
    guard status.st_size > 0, status.st_size <= Snapshot.maxBytes else { throw InputError.size }
    let file = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
    var data = Data()
    while let chunk = try file.read(upToCount: Snapshot.maxBytes + 1 - data.count), !chunk.isEmpty {
      data.append(chunk)
      guard data.count <= Snapshot.maxBytes else { throw InputError.size }
    }
    return try Snapshot.parse(data)
  }

  static func load(source: Source, file: URL?, demo: URL?, now: Int64) throws -> Snapshot {
    switch source {
    case .demo:
      guard let demo else { throw InputError.unavailable }
      return try read(demo).preview(at: now)
    case .mac:
      return try Snapshot.thisMac(at: now)
    case .file:
      guard let file else { throw InputError.unavailable }
      return try read(file)
    }
  }
}
