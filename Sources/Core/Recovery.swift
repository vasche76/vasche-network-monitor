import Darwin
import Foundation

struct RecoveryPolicy {
  private var failures: [TimeInterval] = []
  mutating func nextDelay(now: TimeInterval, code: Int32, signalled: Bool) -> TimeInterval? {
    if !signalled && code == 0 { return nil }
    failures.removeAll { $0 <= now - 300 }
    let delays: [TimeInterval] = [6, 20, 60]
    guard failures.count < delays.count else { return nil }
    let delay = delays[failures.count]
    failures.append(now)
    return delay
  }
}

// One process per executable, even when opened outside Launch Services.
final class SessionLock {
  private let fd: Int32
  init?(_ file: URL) {
    let n = Darwin.open(file.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
    guard n >= 0 else { return nil }
    guard flock(n, LOCK_EX | LOCK_NB) == 0 else {
      Darwin.close(n)
      return nil
    }
    fd = n
  }
  deinit { Darwin.close(fd) }
}
