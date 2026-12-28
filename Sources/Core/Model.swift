import Foundation

func tr(_ english: String, _ russian: String) -> String {
  Locale.preferredLanguages.first?.hasPrefix("ru") == true ? russian : english
}

enum Slot: String, CaseIterable, Codable {
  case router1, router2, server1, server2, server3, tunnel, web, lab, mac, disk

  var title: String {
    switch self {
    case .router1: return tr("Router A", "Роутер A")
    case .router2: return tr("Router B", "Роутер B")
    case .server1: return tr("Server A", "Сервер A")
    case .server2: return tr("Server B", "Сервер B")
    case .server3: return tr("Server C", "Сервер C")
    case .tunnel: return "WireGuard"
    case .web: return tr("Web service", "Веб-сервис")
    case .lab: return tr("Job queue", "Очередь задач")
    case .mac: return "Mac"
    case .disk: return tr("Storage", "Диск")
    }
  }

  var lifetime: Int64 {
    switch self {
    case .web: return 180
    case .lab: return 480
    case .mac, .disk: return 300
    default: return 7200
    }
  }
}

enum Tone: String, Codable, CaseIterable {
  case good = "ok"
  case warn = "warning"
  case bad = "down"
  case dim = "unknown"
  var description: String {
    switch self {
    case .good: return tr("Healthy", "В норме")
    case .warn: return tr("Warning", "Внимание")
    case .bad: return tr("Down", "Сбой")
    case .dim: return tr("No data", "Нет данных")
    }
  }
}

enum Monitor {
  static var displayLocale: Locale { Locale(identifier: tr("en_US", "ru_RU")) }
  static var now: Int64 { Int64(Date().timeIntervalSince1970) }
  static func stamp(_ value: Int64?, now: Int64) -> String {
    guard let value else { return "—" }
    let date = Date(timeIntervalSince1970: Double(value))
    let sameDay = Calendar.current.isDate(
      date, inSameDayAs: Date(timeIntervalSince1970: Double(now)))
    let formatter = DateFormatter()
    formatter.dateFormat = sameDay ? "HH:mm" : "dd.MM HH:mm"
    return formatter.string(from: date)
  }
  static func number(_ value: Double?) -> String {
    guard let value else { return "—" }
    return value.formatted(.number.precision(.fractionLength(0...1)).locale(displayLocale))
  }
  static func pct(_ value: Double?) -> String {
    value == nil ? "—" : number(value) + "%"
  }
  static func duration(_ value: Int?) -> String {
    guard let s = value else { return "—" }
    if s >= 86400 { return "\(s / 86400)" + tr("d ", " д ") + "\(s / 3600 % 24)" + tr("h", " ч") }
    if s >= 3600 { return "\(s / 3600)" + tr("h ", " ч ") + "\(s / 60 % 60)" + tr("m", " мин") }
    if s >= 60 { return "\(s / 60)" + tr("m ", " мин ") + "\(s % 60)" + tr("s", " с") }
    return "\(s)" + tr("s", " с")
  }
}

struct Probe: Codable {
  var name: String
  var status: Tone
  var ms: Int?
  var display: String { ms.map { "\($0)" + tr(" ms", " мс") } ?? status.description }
}

// Only these display fields are read. There are no addresses or credentials in the schema.
struct Sample: Codable {
  var id: Slot
  var at: Int64
  var status: Tone
  var title: String?
  var cpu: Double?, ram: Double?, ramMB: Double?, uptime: Int?
  var freeGB: Double?, totalGB: Double?, disk: Double?
  var meshOnline: Int?, meshTotal: Int?, primary: Probe?, secondary: Probe?
  var service: String?, handshake: Int?, txKB: Double?, rxKB: Double?
  var platform: String?, http: String?, queue: Int?, failed: Int?, cores: Int?

  func validate() throws {
    func require(_ value: Bool) throws { if !value { throw InputError.invalid } }
    try require((1...4_102_444_800).contains(at))
    for value in [cpu, ram, disk].compactMap({ $0 }) { try require((0...100).contains(value)) }
    for value in [ramMB, freeGB, totalGB, rxKB, txKB].compactMap({ $0 }) {
      try require((0...1_000_000_000_000).contains(value))
    }
    if let totalGB { try require(totalGB > 0 && (freeGB ?? 0) <= totalGB) }
    for n in [
      uptime, handshake, meshOnline, meshTotal, queue, failed, cores, primary?.ms, secondary?.ms,
    ].compactMap({ $0 }) {
      try require((0...Int(Int32.max)).contains(n))
    }
    if meshOnline != nil || meshTotal != nil {
      guard let meshOnline, let meshTotal else { throw InputError.invalid }
      try require(meshTotal > 0 && meshOnline <= meshTotal)
    }
    for field in [title, platform, service, http, primary?.name, secondary?.name].compactMap({ $0 })
    {
      try require(
        field.utf8.count <= 80 && !field.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      try require(field.rangeOfCharacter(from: .controlCharacters) == nil)
    }
  }
}

struct Snapshot: Codable {
  var version = 1
  var nodes: [Sample]
  var backups: BackupSummary?
  var invalidBackups = false
  static let maxBytes = 65_536

  static func parse(_ data: Data) throws -> Snapshot {
    guard !data.isEmpty, data.count <= maxBytes else { throw InputError.size }
    guard let input = try? JSONDecoder().decode(Snapshot.self, from: data),
      input.version == 1, input.nodes.count <= Slot.allCases.count
    else { throw InputError.invalid }
    var seen = Set<Slot>()
    for item in input.nodes {
      guard seen.insert(item.id).inserted else { throw InputError.duplicate }
      try item.validate()
    }
    return input
  }

  // The bundled fixture is the only input whose dates are relative.
  func preview(at now: Int64) -> Snapshot {
    let anchor = nodes.map(\.at).max() ?? backups?.at ?? now
    let delta = now - anchor
    var copy = self
    for i in copy.nodes.indices { copy.nodes[i].at += delta }
    copy.backups?.shiftDemo(by: delta)
    return copy
  }

  static func thisMac(at now: Int64) throws -> Snapshot {
    let process = ProcessInfo.processInfo
    let attributes = try FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())
    guard let size = (attributes[.systemSize] as? NSNumber)?.doubleValue,
      let free = (attributes[.systemFreeSize] as? NSNumber)?.doubleValue,
      size > 0, (0...size).contains(free)
    else { throw InputError.unavailable }
    return try local(at: now, cores: process.activeProcessorCount, uptime: Int(process.systemUptime),
                     size: size, free: free)
  }

  static func local(at now: Int64, cores: Int, uptime: Int, size: Double, free: Double) throws -> Snapshot {
    guard cores > 0, uptime >= 0, size.isFinite, size > 0, (0...size).contains(free)
    else { throw InputError.unavailable }
    let host = Sample(id: .mac, at: now, status: .good, title: tr("This Mac", "Этот Mac"),
                      uptime: uptime, cores: cores)
    let used = (1 - free / size) * 100
    let drive = Sample(
      id: .disk, at: now, status: used >= 90 ? .warn : .good,
      title: tr("Home volume", "Домашний том"),
      freeGB: free / 1e9, totalGB: size / 1e9, disk: used)
    return Snapshot(nodes: [host, drive])
  }
}

enum InputError: Error {
  case size, invalid, duplicate, unavailable
  var message: String {
    switch self {
    case .size:
      return tr("Expected a file of 1–65,536 bytes", "Файл должен быть от 1 до 65 536 байт")
    case .invalid: return tr("Check the JSON fields and version", "Проверьте поля и версию JSON")
    case .duplicate: return tr("Repeated node ID in file", "Повторяется ID узла")
    case .unavailable: return tr("Cannot read data source", "Источник недоступен")
    }
  }
}

enum Source: String {
  case demo, mac, file
  static func needsSetup(saved: String?, seen: Bool) -> Bool {
    !seen && saved.flatMap(Source.init(rawValue:)) == nil
  }
  var label: String {
    switch self {
    case .demo: return tr("Demo", "Демо")
    case .mac: return tr("This Mac", "Этот Mac")
    case .file: return "JSON"
    }
  }
}

@dynamicMemberLookup
struct Node {
  let id: Slot
  let title: String
  let stamp: Int64?
  let tone: Tone
  let sample: Sample?

  init(_ id: Slot, sample input: Sample?, now: Int64) {
    self.id = id
    title = input?.title ?? id.title
    stamp = input?.at
    guard var item = input, item.status != .dim, item.at <= now, now - item.at < id.lifetime else {
      tone = .dim
      sample = nil
      return
    }
    // Recompute from the original measurement on every refresh, even between polls.
    if id == .tunnel, let age = item.handshake {
      item.handshake = age + Int(now - item.at)
    }
    sample = item
    let probes: [Tone] = [item.primary?.status ?? .dim, item.secondary?.status ?? .dim]
    let probeWarning = probes.contains(.bad) || probes.contains(.warn)
    let caution =
      (item.meshOnline ?? 0) < (item.meshTotal ?? 0) || (item.failed ?? 0) > 0
      || (item.handshake ?? 0) > 180 || item.http == "down" || probeWarning
    tone = item.status == .good && caution ? .warn : item.status
  }

  subscript<T>(dynamicMember key: KeyPath<Sample, T?>) -> T? { sample?[keyPath: key] }
  var meshText: String {
    guard let online = sample?.meshOnline, let total = sample?.meshTotal else { return "—" }
    return "\(online) / \(total)"
  }
  var meshTone: Tone {
    guard let online = sample?.meshOnline, let total = sample?.meshTotal else { return .dim }
    return online < total ? .warn : .good
  }
  var handshakeText: String { Monitor.duration(sample?.handshake) }
}

struct Board {
  let nodes: [Node]
  let now: Int64
  let source: Source
  let issue: InputError?
  let backups: BackupDisplay
  var latest: Int64? { nodes.compactMap(\.stamp).filter { $0 <= now }.max() }
  var stamp: String { Monitor.stamp(latest, now: now) }

  init(_ snapshot: Snapshot?, now: Int64, source: Source, issue: InputError? = nil) {
    self.now = now
    self.source = source
    self.issue = issue
    backups = BackupDisplay(snapshot, now: now)
    nodes = Slot.allCases.map { slot in
      Node(slot, sample: snapshot?.nodes.first { $0.id == slot }, now: now)
    }
  }
  func node(_ slot: Slot) -> Node {
    nodes.first { $0.id == slot } ?? Node(slot, sample: nil, now: now)
  }
}
