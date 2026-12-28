import Foundation

/// A capacity reading and the archives stored on the same volume.
/// The panel consumes only the supplied values. It never opens a backup.
struct BackupSummary: Codable {
  static let maxBytes: Int64 = 1_000_000_000_000_000
  static let maxTime: Int64 = 4_102_444_800
  static let lifetime: Int64 = 7_200

  struct Archive: Codable, Identifiable {
    let title: String
    let bytes: Int64?
    var last: Int64?
    let count: Int
    var id: String { title }

    private enum CodingKeys: String, CodingKey { case title, bytes, last, count }

    init(from decoder: Decoder) throws {
      let fields = try decoder.container(keyedBy: CodingKeys.self)
      let name = try fields.decode(String.self, forKey: .title)
      title = name.trimmingCharacters(in: .whitespacesAndNewlines)
      // Both keys are required, even for empty slots. A missing size is not zero.
      bytes = try fields.decode(Int64?.self, forKey: .bytes)
      last = try fields.decode(Int64?.self, forKey: .last)
      count = try fields.decode(Int.self, forKey: .count)
      guard !title.isEmpty, name.utf8.count <= 32,
        name.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil,
        (0...1_000_000).contains(count), (count == 0) == (last == nil),
        bytes.map({ (1...BackupSummary.maxBytes).contains($0) }) ?? (count == 0)
      else { throw InputError.invalid }
    }

    func encode(to encoder: Encoder) throws {
      var fields = encoder.container(keyedBy: CodingKeys.self)
      try fields.encode(title, forKey: .title)
      try fields.encode(bytes, forKey: .bytes)
      try fields.encode(last, forKey: .last)
      try fields.encode(count, forKey: .count)
    }
  }

  var at: Int64
  let totalBytes: Int64
  let freeBytes: Int64
  var archives: [Archive]
  var usedBytes: Int64 { totalBytes - freeBytes }

  init(from decoder: Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    at = try fields.decode(Int64.self, forKey: .at)
    totalBytes = try fields.decode(Int64.self, forKey: .totalBytes)
    freeBytes = try fields.decode(Int64.self, forKey: .freeBytes)
    archives = try fields.decode([Archive].self, forKey: .archives)
    guard (1...Self.maxTime).contains(at), (1...Self.maxBytes).contains(totalBytes),
      freeBytes >= 0, freeBytes <= totalBytes, (1...4).contains(archives.count)
    else { throw InputError.invalid }
    var remaining = usedBytes
    var seen = Set<String>()
    for archive in archives {
      let key = archive.title.folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
      let size = archive.bytes ?? 0
      guard seen.insert(key).inserted, size <= remaining,
        archive.last.map({ (1...at).contains($0) }) ?? true
      else { throw InputError.invalid }
      remaining -= size
    }
  }

  mutating func shiftDemo(by delta: Int64) {
    at += delta
    for i in archives.indices {
      if let time = archives[i].last { archives[i].last = time + delta }
    }
  }
}

enum BackupDisplay {
  case hidden, invalid, future
  case measured(BackupSummary, stale: Bool)

  init(_ snapshot: Snapshot?, now: Int64) {
    if snapshot?.invalidBackups == true { self = .invalid }
    else if let value = snapshot?.backups {
      if value.at > now { self = .future }
      else { self = .measured(value, stale: now - value.at >= BackupSummary.lifetime) }
    } else { self = .hidden }
  }
}

// A bad backup block cannot invalidate the normal network readings.
// Keep the two optional null keys when re-encoding valid data.
extension Snapshot {
  enum CodingKeys: String, CodingKey { case version, nodes, backups }

  init(from decoder: Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    version = try fields.decode(Int.self, forKey: .version)
    nodes = try fields.decode([Sample].self, forKey: .nodes)
    do {
      backups = try fields.decodeIfPresent(BackupSummary.self, forKey: .backups)
    } catch {
      invalidBackups = true
    }
  }
}
