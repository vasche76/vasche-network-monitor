import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor final class Live: ObservableObject {
  @Published var board = Board(nil, now: Monitor.now, source: .demo)
  private let prefs = UserDefaults.standard
  private var pending: Task<Void, Never>?
  private(set) var source =
    Source(rawValue: UserDefaults.standard.string(forKey: "source") ?? "") ?? .demo
  var updated: (() -> Void)?

  func select(_ kind: Source, file: URL? = nil) {
    pending?.cancel()
    pending = nil
    source = kind
    prefs.set(kind.rawValue, forKey: "source")
    if let file { prefs.set(file.path, forKey: "file") } else { prefs.removeObject(forKey: "file") }
    board = Board(nil, now: Monitor.now, source: kind)
    updated?()
    refresh()
  }

  func refresh() {
    guard pending == nil else { return }
    let kind = source
    let url = prefs.string(forKey: "file").map { URL(fileURLWithPath: $0) }
    let example = Bundle.main.url(forResource: "demo", withExtension: "json")
    pending = Task { [weak self] in
      let snapshot = await Task.detached(priority: .utility) {
        Result { try Input.load(source: kind, file: url, demo: example, now: Monitor.now) }
      }.value
      guard let self, !Task.isCancelled else { return }
      self.pending = nil
      switch snapshot {
      case .success(let value):
        self.board = Board(value, now: Monitor.now, source: kind)
      case .failure(let error):
        self.board = Board(
          nil, now: Monitor.now, source: kind, issue: error as? InputError ?? .unavailable)
      }
      self.updated?()
    }
  }
}

private struct DesktopCard: View {
  @ObservedObject var state: Live
  @State private var hovered = false
  var body: some View {
    FittedCard(board: state.board, hovered: hovered)
      .onHover { hovered = $0 }
  }
}
@MainActor private final class DesktopWindow: NSPanel {
  var refresh: (() -> Void)?
  var showMenu: ((NSEvent) -> Void)?
  var positionChanged: (() -> Void)?
  private var anchor: NSPoint?
  var drag: ((NSPoint, NSPoint, NSRect) -> Void)?
  private var grab: NSPoint = .zero
  private var moved = false
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
  override func sendEvent(_ event: NSEvent) {
    switch event.type {
    case .rightMouseDown:
      anchor = nil
      showMenu?(event)
    case .leftMouseDown:
      if event.modifierFlags.contains(.control) {
        anchor = nil
        showMenu?(event)
        return
      }
      anchor = NSEvent.mouseLocation
      let local = event.locationInWindow
      grab = NSPoint(x: local.x / frame.width, y: local.y / frame.height)
      moved = false
    case .leftMouseDragged:
      guard let p = anchor else { return }
      let point = NSEvent.mouseLocation
      let dx = point.x - p.x
      let dy = point.y - p.y
      if !moved && hypot(dx, dy) < 4 { return }
      moved = true
      if let display = NSScreen.screens.first(where: { $0.frame.contains(point) }) {
        drag?(point, grab, display.visibleFrame)
      }
    case .leftMouseUp:
      guard anchor != nil else { return }
      anchor = nil
      if moved { positionChanged?() } else if event.clickCount == 1 { refresh?() }
    default: super.sendEvent(event)
    }
  }
}
@MainActor final class DesktopDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
  private let defaults = UserDefaults.standard
  private let live = Live()
  private var held: SessionLock?
  private var panel: DesktopWindow!
  private var item: NSStatusItem!
  private var timer: Timer?
  private var setup: NSWindow?
  private var selection: Task<Void, Never>?
  private let menu = NSMenu()
  private var initialOrigin: NSPoint?
  private var layout: PanelLayout { PanelLayout(live.board.backups) }
  private var enlarged: Bool { defaults.bool(forKey: "enlarged") }

  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.disableRelaunchOnLogin()
    NSApp.setActivationPolicy(.accessory)
    guard let file = Bundle.main.executableURL, let lock = SessionLock(file) else {
      NSApp.terminate(nil)
      return
    }
    held = lock
    let display = NSScreen.main ?? NSScreen.screens.first
    guard let display = display else { exit(1) }
    var initial = layout.frame(in: display.visibleFrame, enlarged: enlarged)
    if let saved = defaults.string(forKey: "position") {
      let point = NSPointFromString(saved)
      if let on = NSScreen.screens.first(where: { $0.frame.contains(point) }) {
        initialOrigin = point
        initial = layout.frame(in: on.visibleFrame, enlarged: enlarged, origin: point)
      }
    }
    let box = DesktopWindow(
      contentRect: initial,
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel = box
    box.title = "Vasche Network Monitor"
    box.isReleasedWhenClosed = false
    box.hidesOnDeactivate = false
    box.becomesKeyOnlyIfNeeded = true
    box.backgroundColor = .clear
    box.isOpaque = false
    box.isExcludedFromWindowsMenu = true
    box.hasShadow = true
    box.isMovable = false
    box.animationBehavior = .none
    box.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
    setLevel()
    let host = NSHostingView(rootView: DesktopCard(state: live))
    host.sizingOptions = []
    host.setAccessibilityLabel("Vasche Network Monitor")
    box.contentView = host
    box.setFrame(initial, display: false)
    box.drag = { [weak self] point, grab, visible in
      guard let self else { return }
      self.initialOrigin = nil
      let size = self.layout.size(in: visible, enlarged: self.enlarged)
      let origin = NSPoint(x: point.x - grab.x * size.width, y: point.y - grab.y * size.height)
      let frame = self.layout.frame(in: visible, enlarged: self.enlarged, origin: origin)
      self.panel.setFrame(frame, display: true)
    }
    box.refresh = { [weak self] in self?.read() }
    box.showMenu = { [weak self] ev in
      guard let self = self, let view = self.panel.contentView else { return }
      NSMenu.popUpContextMenu(self.menu, with: ev, for: view)
    }
    box.positionChanged = { [weak self] in self?.savePosition() }
    menu.delegate = self
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = NSImage(
      systemSymbolName: "waveform.path.ecg", accessibilityDescription: "Vasche Network Monitor")
    item.button?.image?.isTemplate = true
    item.menu = menu
    live.updated = { [weak self] in
      guard let self else { return }
      self.screens()
      self.initialOrigin = nil
      self.updateToolTip()
    }
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(woke), name: NSWorkspace.didWakeNotification, object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(woke), name: NSWorkspace.screensDidWakeNotification, object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(screens), name: NSApplication.didChangeScreenParametersNotification,
      object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(woke), name: .NSSystemClockDidChange, object: nil)
    if !defaults.bool(forKey: "hidden") { box.orderFrontRegardless() }
    let scheduled = Timer(
      timeInterval: 15, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
    scheduled.tolerance = 1
    RunLoop.main.add(scheduled, forMode: .common)
    timer = scheduled
    live.refresh()
    if Source.needsSetup(saved: defaults.string(forKey: "source"), seen: defaults.bool(forKey: "seenSetup")) {
      showSetup()
    }
  }

  @objc private func showSetup() {
    if setup == nil {
      let card = SetupCard { [weak self] choice in
        switch choice {
        case .demo: self?.useDemo()
        case .mac: self?.useMac()
        case .file: self?.chooseFile()
        }
      }
      let window = NSWindow(contentViewController: NSHostingController(rootView: card))
      window.styleMask = [.titled, .closable]
      window.appearance = NSAppearance(named: .darkAqua)
      window.title = "Vasche Network Monitor"
      window.isReleasedWhenClosed = false
      if let view = window.contentView { window.setContentSize(view.fittingSize) }
      window.center()
      setup = window
    }
    NSApp.activate()
    setup?.makeKeyAndOrderFront(nil)
    defaults.set(true, forKey: "seenSetup")
  }

  private func updateToolTip() {
    let board = live.board
    let head = board.source.label + " · " + (board.issue?.message ?? board.stamp)
    item.button?.toolTip = "Vasche Monitor · " + head
    let summary = board.nodes.map { node in
      node.title + " · " + Monitor.stamp(node.stamp, now: board.now) + " · " + node.tone.description
    }.joined(separator: "\n")
    panel.contentView?.toolTip =
      head + "\n\n" + summary + "\n\n"
      + tr(
        "Click to refresh. Right-click for sources.",
        "Щелчок обновляет данные. Правая кнопка открывает меню.")
  }
  private func setLevel() {
    panel.level =
      defaults.bool(forKey: "above")
      ? .floating : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
  }
  private func savePosition() {
    defaults.set(NSStringFromPoint(panel.frame.origin), forKey: "position")
  }
  @objc func tick() { live.refresh() }
  @objc func woke() { live.refresh() }
  @objc func screens() {
    guard let screen = panel.screen ?? NSScreen.main else { return }
    let next = layout.frame(
      in: screen.visibleFrame, enlarged: enlarged, origin: initialOrigin, previous: panel.frame)
    if next != panel.frame { panel.setFrame(next, display: true) }
  }
  @objc func read() { live.refresh() }
  @objc func toggle() {
    if panel.isVisible {
      panel.orderOut(nil)
      defaults.set(true, forKey: "hidden")
    } else {
      show()
    }
  }
  private func show() {
    defaults.set(false, forKey: "hidden")
    screens()
    panel.orderFrontRegardless()
    live.refresh()
  }
  @objc func raise() {
    defaults.set(!defaults.bool(forKey: "above"), forKey: "above")
    setLevel()
    show()
  }
  @objc func scale() {
    defaults.set(!defaults.bool(forKey: "enlarged"), forKey: "enlarged")
    initialOrigin = nil
    show()
    savePosition()
  }
  @objc func reset() {
    guard let v = NSScreen.main?.visibleFrame else { return }
    initialOrigin = nil
    panel.setFrame(layout.frame(in: v, enlarged: enlarged), display: true)
    show()
    savePosition()
  }
  private func selectSource(_ kind: Source, file: URL? = nil) {
    selection?.cancel()
    selection = nil
    setup?.orderOut(nil)
    live.select(kind, file: file)
    show()
  }
  @objc func useDemo() { selectSource(.demo) }
  @objc func useMac() { selectSource(.mac) }
  @objc func chooseFile() {
    let picker = NSOpenPanel()
    picker.canChooseDirectories = false
    picker.allowsMultipleSelection = false
    picker.allowedContentTypes = [.json]
    picker.message = tr(
      "Choose a local JSON snapshot. The panel rereads it every 15 seconds.",
      "Выберите локальный файл JSON. Панель читает его каждые 15 секунд.")
    NSApp.activate()
    selection?.cancel()
    guard picker.runModal() == .OK, let url = picker.url else { return }
    // A bad file must never replace a working selection or its saved preference.
    selection = Task { [weak self] in
      let result = await Task.detached(priority: .userInitiated) {
        Result { try Input.read(url) }
      }.value
      guard !Task.isCancelled, let self else { return }
      self.selection = nil
      switch result {
      case .success:
        self.selectSource(.file, file: url)
      case .failure(let error):
        let alert = NSAlert()
        alert.messageText = tr("Cannot open this snapshot", "Не удалось открыть файл")
        alert.informativeText = ((error as? InputError) ?? .unavailable).message
          + "\n" + tr("Your previous source is still selected.", "Прежний источник сохранён.")
        alert.addButton(withTitle: tr("Choose another…", "Выбрать другой…"))
        alert.addButton(withTitle: tr("Cancel", "Отмена"))
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn { self.chooseFile() }
      }
    }
  }
  @objc func quit() { NSApp.terminate(nil) }
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    func add(_ t: String, _ a: Selector? = nil, _ on: Bool = false) {
      let m = NSMenuItem(title: t, action: a, keyEquivalent: "")
      m.target = self
      m.isEnabled = a != nil
      m.state = on ? .on : .off
      menu.addItem(m)
    }
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    add("Vasche Network Monitor " + version)
    if let issue = live.board.issue { add(issue.message) }
    menu.addItem(.separator())
    add(tr("Choose a data source…", "Выбрать источник данных…"), #selector(showSetup))
    add(Source.demo.label, #selector(useDemo), live.source == .demo)
    add(Source.mac.label, #selector(useMac), live.source == .mac)
    add(tr("Open JSON file…", "Открыть файл JSON…"), #selector(chooseFile), live.source == .file)
    add(tr("Refresh", "Обновить"), #selector(read))
    menu.addItem(.separator())
    add(
      panel.isVisible ? tr("Hide panel", "Скрыть панель") : tr("Show panel", "Показать панель"),
      #selector(toggle))
    add(tr("Reset position", "Вернуть в правый верхний угол"), #selector(reset))
    add(tr("Keep on top", "Поверх окон"), #selector(raise), defaults.bool(forKey: "above"))
    add(tr("Larger panel", "Увеличить"), #selector(scale), defaults.bool(forKey: "enlarged"))
    menu.addItem(.separator())
    add(tr("Quit Vasche Monitor", "Завершить Vasche Monitor"), #selector(quit))
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    show()
    return true
  }
  func applicationWillTerminate(_ notification: Notification) {
    selection?.cancel()
    timer?.invalidate()
    NotificationCenter.default.removeObserver(self)
    NSWorkspace.shared.notificationCenter.removeObserver(self)
    if panel != nil { savePosition() }
  }
}

@main struct DesktopMain {
  @MainActor static func main() {
    let app = NSApplication.shared
    let delegate = DesktopDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
  }
}
