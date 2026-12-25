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
