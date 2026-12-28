import Foundation

@main
struct Checks {
  static func main() throws {
    var count = 0
    func expect(_ condition: Bool, _ message: String) {
      guard condition else { fatalError("FAILED: " + message) }
      count += 1
    }
    func rejected(_ label: String, _ read: () throws -> Snapshot) {
      do {
        _ = try read()
        expect(false, label)
      } catch { count += 1 }
    }
    let now: Int64 = 1_800_000_000
    let fixture = URL(fileURLWithPath: "Examples/demo.json")
    let raw = try Input.read(fixture)
    let demo = try Input.load(source: .demo, file: nil, demo: fixture, now: now)
    let board = Board(demo, now: now, source: .demo)
    expect(Set(board.nodes.map(\.id)).count == 10 && board.nodes.count == 10, "ten unique slots")
    expect(board.nodes.filter { $0.tone == .good }.count == 9, "demo health")
    expect(board.node(.router2).tone == .warn, "one missing mesh unit")
    expect(board.node(.router1).primary?.ms == 48, "probe data")
    expect(board.node(.server2).freeGB == 836, "server space")
    expect(board.latest == now && board.node(.tunnel).handshake == 47, "demo timing")
    try checkBackups(raw: raw, demo: demo, now: now, expect: expect)
    let fromFile = try Input.load(source: .file, file: fixture, demo: fixture, now: now)
    expect(fromFile.nodes.map(\.at) == raw.nodes.map(\.at), "imported timestamps are untouched")
    expect(
      Board(fromFile, now: now, source: .file).nodes.allSatisfy { $0.tone == .dim },
      "old fixture stays old")
    rejected("missing file must not fall back to demo") {
      try Input.load(source: .file, file: nil, demo: fixture, now: now)
    }
    for slot in Slot.allCases {
      let row = Sample(id: slot, at: now, status: .good, cpu: 12)
      let current = Node(slot, sample: row, now: now + slot.lifetime - 1)
      let expired = Node(slot, sample: row, now: now + slot.lifetime)
      expect(current.tone == .good && current.cpu == 12, "fresh \(slot)")
      expect(expired.tone == .dim && expired.cpu == nil, "expired \(slot)")
      expect(Node(slot, sample: row, now: now - 1).tone == .dim, "future \(slot)")
    }
    expect(
      Node(.tunnel, sample: Sample(id: .tunnel, at: now, status: .good, handshake: 181), now: now)
        .tone == .warn, "handshake age")
    let handshake = Sample(id: .tunnel, at: now - 80, status: .good, handshake: 100)
    let recent = Node(.tunnel, sample: handshake, now: now)
    let idle = Node(.tunnel, sample: handshake, now: now + 1)
    expect(recent.handshake == 180 && recent.tone == .good, "handshake boundary")
    expect(idle.handshake == 181 && idle.tone == .warn, "idle tunnel between polls")
    expect(handshake.handshake == 100, "age in input stays unchanged")
    if CommandLine.arguments.count == 2 {
      let output = try Input.read(URL(fileURLWithPath: CommandLine.arguments[1]))
      guard let time = output.nodes.first?.at else { fatalError("Missing collector fixture") }
      let panel = Board(output, now: time, source: .file)
      expect(output.nodes.count == 3 && panel.nodes.filter { $0.tone == .good }.count == 3,
             "three collector rows")
      expect(panel.node(.router1).cpu == 17 && panel.node(.router1).ram == 25, "Keenetic")
      expect(panel.node(.server1).service == "Xray API" && panel.node(.server1).ramMB == 24.7,
             "Xray heap")
      expect(panel.node(.tunnel).handshake == 52 && panel.node(.tunnel).rxKB == 21.5,
             "WireGuard age and counters")
      guard case let .measured(summary, stale) = panel.backups else {
        fatalError("Missing or invalid Python backup fixture")
      }
      expect(!stale && summary.at == time - 120 && summary.usedBytes == 1_285_200_000_000,
             "Python measurement time and capacity")
      expect(summary.archives.map(\.title) == ["Studio", "Workshop", "Mobile", "Spare"],
             "Python labels in configured order")
      expect(summary.archives[0].count == 42 && summary.archives[0].last == time - 1500,
             "Python completion history")
      expect(summary.archives[2].bytes != nil && summary.archives[2].last == nil
             && summary.archives[3].bytes == nil, "Python unfinished and empty slots")
    }
    expect(
      Node(.lab, sample: Sample(id: .lab, at: now, status: .bad, failed: 1), now: now).tone == .bad,
      "explicit down wins")
    expect(
      Node(.web, sample: Sample(id: .web, at: now, status: .good, http: "down"), now: now).tone
        == .warn, "HTTP")
    expect(
      Node(.lab, sample: Sample(id: .lab, at: now, status: .good, failed: 1), now: now).tone
        == .warn, "failed jobs")
    func parsed(_ items: [Sample]) throws -> Snapshot {
      try Snapshot.parse(JSONEncoder().encode(Snapshot(nodes: items)))
    }
    let one = Sample(id: .mac, at: now, status: .good)
    let single = Board(try parsed([one]), now: now, source: .file)
    expect(single.node(.disk).tone == .dim && single.node(.mac).tone == .good, "partial feed")
    rejected("duplicate slot") { try parsed([one, one]) }
    rejected("bad CPU") { try parsed([Sample(id: .mac, at: now, status: .good, cpu: 101)]) }
    rejected("bad text") {
      try parsed([Sample(id: .web, at: now, status: .good, title: "line\nbreak")])
    }
    rejected("negative uptime") {
      try parsed([Sample(id: .mac, at: now, status: .good, uptime: -1)])
    }
    rejected("inconsistent capacity") {
      try parsed([Sample(id: .disk, at: now, status: .good, freeGB: 123, totalGB: 110)])
    }
    rejected("mesh") {
      try parsed([Sample(id: .router1, at: now, status: .good, meshOnline: 3, meshTotal: 1)])
    }
    rejected("milliseconds instead of seconds") {
      try parsed([Sample(id: .server1, at: now * 1000, status: .good)])
    }
    rejected("invalid version") { try Snapshot.parse(Data(#"{"version":2,"nodes":[]}"#.utf8)) }
    rejected("unexpected ID") {
      try Snapshot.parse(
        Data(#"{"version":1,"nodes":[{"id":"unknown","at":1,"status":"ok"}]}"#.utf8))
    }
    rejected("oversized") { try Snapshot.parse(Data(repeating: 32, count: Snapshot.maxBytes + 1)) }
    rejected("bad syntax") { try Snapshot.parse(Data("not json".utf8)) }
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    let temp = dir.appendingPathComponent("test.json")
    try FileManager.default.createSymbolicLink(at: temp, withDestinationURL: fixture)
    rejected("symlink") { try Input.read(temp) }
    rejected("directory") { try Input.read(dir) }
    expect(Source.needsSetup(saved: nil, seen: false), "first run opens source chooser")
    expect(!Source.needsSetup(saved: nil, seen: true), "dismissal is remembered")
    for mode in [Source.demo, .mac, .file] {
      expect(!Source.needsSetup(saved: mode.rawValue, seen: false), "preserve existing source")
    }
    let stats = try Snapshot.local(at: now, cores: 4, uptime: 320, size: 200e9, free: 20e9)
    expect(stats.nodes[0].cores == 4 && stats.nodes[0].uptime == 320, "synthetic Mac readings")
    expect(stats.nodes[1].status == .warn && stats.nodes[1].disk == 90, "disk near capacity")
    rejected("impossible volume") {
      try Snapshot.local(at: now, cores: 4, uptime: 320, size: 20, free: 21)
    }
    expect(stats.nodes.map(\.id) == [.mac, .disk], "no fabricated data in Mac mode")
    _ = try parsed(stats.nodes)
    let executable = URL(fileURLWithPath: CommandLine.arguments[0])
    var holder = SessionLock(executable)
    expect(holder != nil, "acquire lock")
    expect(SessionLock(executable) == nil, "reject second process")
    holder = nil
    expect(SessionLock(executable) != nil, "lock released")
    var policy = RecoveryPolicy()
    expect(policy.nextDelay(now: 0, code: 0, signalled: false) == nil, "intentional quit")
    expect(policy.nextDelay(now: 1, code: 9, signalled: true) == 6, "signal")
    expect(policy.nextDelay(now: 10, code: 1, signalled: false) == 20, "second failure")
    expect(policy.nextDelay(now: 35, code: 9, signalled: true) == 60, "third failure")
    expect(policy.nextDelay(now: 99, code: 1, signalled: false) == nil, "stop restart loop")
    expect(policy.nextDelay(now: 400, code: 1, signalled: false) == 6, "cooldown resets")
    print("Passed \(count) checks")
  }
}

extension Checks {
  static func checkBackups(
    raw: Snapshot, demo: Snapshot, now: Int64, expect: (Bool, String) -> Void
  ) throws {
    guard let original = raw.backups, let data = demo.backups else {
      fatalError("Missing backup fixture")
    }
    let shifted = now - (raw.nodes.map(\.at).max() ?? now)
    expect(data.at == original.at + shifted, "demo volume age")
    expect(data.archives.count == 4 && original.archives.count == 4, "four archive slots")
    for (before, after) in zip(original.archives, data.archives) {
      expect(after.last == before.last.map { $0 + shifted }, "preserve age of each backup")
    }
    expect(data.usedBytes == 1_285_200_000_000, "capacity independent of archive sum")
    expect(data.archives[2].last == nil && data.archives[2].bytes != nil, "incomplete first copy")
    expect(data.archives[3].bytes == nil && data.archives[3].count == 0, "spare slot")
    let roundTrip = try Snapshot.parse(JSONEncoder().encode(demo))
    expect(roundTrip.backups?.archives.count == 4, "explicit nulls survive round trip")

    func display(_ input: Snapshot, _ time: Int64) -> BackupDisplay {
      Board(input, now: time, source: .file).backups
    }
    func hidden(_ value: BackupDisplay) -> Bool {
      if case .hidden = value { return true }
      return false
    }
    func stale(_ value: BackupDisplay) -> Bool? {
      if case .measured(_, let old) = value { return old }
      return nil
    }
    expect(stale(display(raw, now)) == true, "file dates do not shift")
    expect(stale(display(demo, data.at + 7199)) == false, "still current")
    expect(stale(display(demo, data.at + 7200)) == true, "stale after two hours")
    if case .future = display(demo, data.at - 1) {
      expect(true, "future measurement warning without numbers")
    } else { fatalError("Future measurement shown as valid") }
    let fields = try JSONSerialization.jsonObject(with: JSONEncoder().encode(demo.nodes))
    func parse(_ block: Any?) throws -> Snapshot {
      var input: [String: Any] = ["version": 1, "nodes": fields]
      input["backups"] = block
      return try Snapshot.parse(JSONSerialization.data(withJSONObject: input))
    }
    let missing = try parse(nil)
    let empty = try parse(NSNull())
    expect(hidden(display(missing, now)) && hidden(display(empty, now)), "old schema and null")
    typealias Object = [String: Any]
    let row: Object = ["title": "Desk", "bytes": 600, "last": now, "count": 1]
    let valid: Object = ["at": now, "totalBytes": 1_000, "freeBytes": 400, "archives": [row]]
    func changing(_ input: Object, _ key: String, _ replacement: Any?) -> Object {
      var copy = input
      copy[key] = replacement
      return copy
    }
    let full = try parse(valid)
    expect(full.backups?.usedBytes == 600, "sum equal to used accepted")
    let spare: Object = ["title": "Spare", "bytes": NSNull(), "last": NSNull(), "count": 0]
    let vacant = try parse(["at": 1, "totalBytes": 1, "freeBytes": 1, "archives": [spare]])
    expect(vacant.backups?.usedBytes == 0, "nothing in use")
    let maxName = String(repeating: "я", count: 16)
    let upper: Object = ["title": maxName, "bytes": BackupSummary.maxBytes,
                         "last": BackupSummary.maxTime, "count": 1_000_000]
    let limits = try parse(["at": BackupSummary.maxTime, "totalBytes": BackupSummary.maxBytes,
                            "freeBytes": 0, "archives": [upper]])
    expect(limits.backups?.archives.first?.title == maxName, "inclusive upper limits")
    let other = changing(spare, "title", " dESK ")
    var invalid: [Any] = [true, "not an object", [row], Object()]
    let badValues: [(String, Any?)] = [
      ("at", nil), ("at", 0), ("at", now * 1000), ("at", 1.25), ("at", true),
      ("totalBytes", 0), ("totalBytes", 1_000_000_000_000_001),
      ("freeBytes", -1), ("freeBytes", 1_001), ("freeBytes", 401), ("freeBytes", "10"),
      ("archives", nil), ("archives", []), ("archives", [row, other]),
      ("archives", [spare, spare]), ("archives", [row, row]), ("archives", NSNull()),
      ("archives", (1...5).map { changing(spare, "title", String($0)) }),
    ]
    for (key, value) in badValues { invalid.append(changing(valid, key, value)) }
    let badRows: [(String, Any?)] = [
      ("title", ""), ("title", "  "), ("title", "a\nb"), ("title", "a\u{2028}b"),
      ("title", "a\u{0007}b"), ("title", maxName + "x"), ("title", nil),
      ("bytes", 0), ("bytes", -1), ("bytes", 600.5), ("bytes", NSNull()), ("bytes", nil),
      ("last", 0), ("last", NSNull()), ("last", now + 1), ("last", "1"), ("last", nil),
      ("count", -1), ("count", 0), ("count", 1_000_001), ("count", true), ("count", nil),
    ]
    for (key, value) in badRows {
      invalid.append(changing(valid, "archives", [changing(row, key, value)]))
    }
    invalid.append(changing(valid, "archives", [changing(spare, "count", 1)]))
    invalid.append(changing(valid, "archives", [changing(spare, "last", now)]))
    invalid.append(changing(valid, "archives", [row, changing(spare, "bytes", 1)]))
    let baseline = Board(missing, now: now, source: .file)
    for (i, block) in invalid.enumerated() {
      let snapshot = try parse(block)
      let view = Board(snapshot, now: now, source: .file)
      guard case .invalid = view.backups else { fatalError("Invalid backup block \(i) accepted") }
      expect(snapshot.backups == nil && view.issue == nil
        && view.nodes.map(\.tone) == baseline.nodes.map(\.tone)
        && view.latest == baseline.latest, "isolated backup error \(i)")
    }

    let compact = PanelLayout(.hidden)
    let extended = PanelLayout(display(demo, now))
    expect(compact.height == 716 && PanelLayout.width == 520, "legacy layout")
    expect(extended.height == 900 && PanelLayout(display(full, now)).height < extended.height,
           "backup rows size the panel")
    let large = CGRect(x: 0, y: 30, width: 2560, height: 1400)
    let small = CGRect(x: -1280, y: 12, width: 1280, height: 690)
    let origin = compact.frame(in: large, enlarged: false)
    let newer = extended.frame(in: large, enlarged: false, previous: origin)
    expect(newer.maxX == origin.maxX && newer.maxY == origin.maxY, "keep top right anchor")
    let restored = compact.frame(in: large, enlarged: false, previous: newer)
    expect(restored == origin, "switch back to old source")
    let moved = extended.frame(in: small, enlarged: true, previous: newer)
    expect(small.contains(moved) && moved.height <= 659, "reduced resolution")
    expect(abs(moved.width / moved.height - 520.0 / 900.0) < 0.001, "keep aspect ratio")
    let saved = extended.frame(in: small, enlarged: false, origin: CGPoint(x: -3000, y: -3000))
    expect(saved.origin == small.origin && small.contains(saved), "clamp saved position")
  }
}
