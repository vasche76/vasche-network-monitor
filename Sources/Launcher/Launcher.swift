import AppKit
import Security

enum Panel {
  static let id = "io.github.vasche76.network-monitor.panel"
  static let url = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/MonitorPanel.app")
  static let executable = url.appendingPathComponent("Contents/MacOS/MonitorPanel")

  static func verify(_ bundle: URL) -> Bool {
    // Foundation can spell the same temporary folder two different ways.
    // Normalize the installation root first. No component inside the app may be a symlink.
    let root = Bundle.main.bundleURL.resolvingSymlinksInPath()
    var expected = root
    for component in ["Contents", "Helpers", "MonitorPanel.app", "Contents", "MacOS", "MonitorPanel"] {
      expected.appendPathComponent(component)
      var info = stat()
      guard lstat(expected.path, &info) == 0, (info.st_mode & S_IFMT) != S_IFLNK else { return false }
    }
    let path = bundle.appendingPathComponent("Contents/MacOS/MonitorPanel")
    guard expected.path == path.resolvingSymlinksInPath().path else { return false }
    // Each signed slice has its own CodeDirectory. Validate all of them.
    let allowed = PanelBuild.hashes.map { "cdhash H\"\($0)\"" }.joined(separator: " or ")
    let rule = "identifier \"\(id)\" and (\(allowed))"
    var ticket: SecRequirement?
    var obj: SecStaticCode?
    guard SecRequirementCreateWithString(rule as CFString, SecCSFlags(), &ticket) == errSecSuccess,
      let requirement = ticket,
      SecStaticCodeCreateWithPath(bundle as CFURL, SecCSFlags(), &obj) == errSecSuccess,
      let code = obj
    else { return false }
    let flags = SecCSFlags(
      rawValue: kSecCSStrictValidate | kSecCSCheckNestedCode | kSecCSCheckAllArchitectures)
    return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
  }
}

@MainActor final class Manager: NSObject, NSApplicationDelegate {
  private var lock: SessionLock?
  private var child: Process?
  private var policy = RecoveryPolicy()
  private var ending = false
  private var paused = false
  private var retries = 0

  func applicationDidFinishLaunching(_ notification: Notification) {
    guard let file = Bundle.main.executableURL, let held = SessionLock(file) else {
      NSApp.terminate(nil)
      return
    }
    lock = held
    NSApp.disableRelaunchOnLogin()
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(loggingOut),
      name: NSWorkspace.willPowerOffNotification, object: nil)
    launch()
  }
  @objc private func loggingOut() { ending = true }
  func applicationWillTerminate(_ notification: Notification) { ending = true }

  private func wait(_ delay: TimeInterval) {
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.launch() }
  }
  private func launch() {
    guard !ending, child == nil, !paused else { return }
    guard !NSScreen.screens.isEmpty else {
      wait(5)
      return
    }
    guard
      NSRunningApplication.runningApplications(withBundleIdentifier: Panel.id).allSatisfy({
        $0.isTerminated
      })
    else {
      NSApp.terminate(nil)
      return
    }
    guard Panel.verify(Panel.url) else {
      let alert = NSAlert()
      alert.messageText = "Vasche Network Monitor"
      alert.informativeText = tr(
        "Panel signature mismatch. Download a fresh copy or rebuild the app.",
        "Подпись панели не совпадает. Скачайте приложение заново или пересоберите его.")
      alert.runModal()
      NSApp.terminate(nil)
      return
    }
    let task = Process()
    task.executableURL = Panel.executable
    task.standardInput = FileHandle.nullDevice
    task.standardOutput = FileHandle.nullDevice
    task.standardError = FileHandle.nullDevice
    task.terminationHandler = { [weak self] process in
      DispatchQueue.main.async { self?.finished(process) }
    }
    child = task
    do { try task.run() } catch {
      child = nil
      retry(code: 1, signal: false)
    }
  }
  private func finished(_ task: Process) {
    guard child === task else { return }
    child = nil
    if ending { return }
    if task.terminationReason == .exit && task.terminationStatus == 0 {
      NSApp.terminate(nil)
      return
    }
    retry(code: task.terminationStatus, signal: task.terminationReason == .uncaughtSignal)
  }
  private func retry(code: Int32, signal: Bool) {
    if let sec = policy.nextDelay(
      now: ProcessInfo.processInfo.systemUptime, code: code, signalled: signal)
    {
      retries += 1
      wait(sec)
    } else {
      paused = true
      showStatus()
    }
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if !flag { DispatchQueue.main.async { [weak self] in self?.showStatus() } }
    return false
  }
  private func showStatus() {
    let box = NSAlert()
    box.messageText = "Vasche Network Monitor"
    let running = child?.isRunning == true
    let status =
      paused
      ? tr("Restarts paused after repeated failures.", "Повторные сбои. Автозапуск приостановлен.")
      : running
        ? tr("Panel running.", "Панель работает.") : tr("Waiting to restart.", "Ожидание запуска.")
    box.informativeText = status + "\n" + tr("Restarts: ", "Перезапусков: ") + String(retries)
    box.addButton(withTitle: paused ? tr("Quit", "Завершить") : tr("Close", "Закрыть"))
    if paused { box.addButton(withTitle: tr("Try again", "Повторить")) }
    NSApp.activate()
    let decision = box.runModal()
    guard paused else { return }
    if decision == .alertSecondButtonReturn {
      policy = RecoveryPolicy()
      paused = false
      launch()
    } else {
      NSApp.terminate(nil)
    }
  }
}

@main struct Launcher {
  @MainActor static func main() {
    if CommandLine.arguments.dropFirst().first == "--check-signature" {
      guard Panel.verify(Panel.url) else { exit(1) }
      print("Panel signature verified")
      return
    }
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let manager = Manager()
    app.delegate = manager
    withExtendedLifetime(manager) { app.run() }
  }
}
