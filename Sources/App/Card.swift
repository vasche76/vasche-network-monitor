import SwiftUI

enum Paint {
  static let canvas = Color(red: 0.045, green: 0.063, blue: 0.091)
  static let card = Color(red: 0.089, green: 0.121, blue: 0.166)
  static let line = Color.white.opacity(0.095)
  static let text = Color(red: 0.942, green: 0.962, blue: 0.981)
  static let muted = Color(red: 0.656, green: 0.722, blue: 0.796)
  static let mint = Color(red: 0.335, green: 0.876, blue: 0.775)
  static let sky = Color(red: 0.461, green: 0.698, blue: 1.0)
  static let violet = Color(red: 0.714, green: 0.659, blue: 1.0)
}
extension Tone {
  var ink: Color {
    switch self {
    case .good: return Color(red: 0.32, green: 0.88, blue: 0.656)
    case .warn: return Color(red: 1, green: 0.758, blue: 0.35)
    case .bad: return Color(red: 1, green: 0.408, blue: 0.476)
    case .dim: return Paint.muted
    }
  }
}
struct PulseMark: View {
  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Paint.mint.opacity(0.125))
      RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(
        Paint.mint.opacity(0.25), lineWidth: 1)
      Image(systemName: "waveform.path.ecg").font(.system(size: 23, weight: .semibold))
        .foregroundStyle(Paint.mint)
    }.aspectRatio(1, contentMode: .fit)
  }
}
private struct Indicator: View {
  let tone: Tone
  var size: CGFloat = 7
  var body: some View {
    Circle().fill(tone.ink).frame(width: size, height: size).accessibilityLabel(tone.description)
  }
}
private struct Bar: View {
  let percent: Double?
  let color: Color
  var body: some View {
    GeometryReader { geo in
      ZStack(alignment: .leading) {
        Capsule().fill(Color.white.opacity(0.10))
        if let p = percent, p > 0 {
          Capsule().fill(color).frame(width: min(geo.size.width, max(2, geo.size.width * p / 100)))
        }
      }
    }.frame(height: 4).accessibilityHidden(true)
  }
}
private struct CardBack: ViewModifier {
  func body(content: Content) -> some View {
    content.background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Paint.card))
      .overlay(
        RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(
          Paint.line, lineWidth: 0.9))
  }
}
private struct Hairline: View {
  var body: some View {
    Rectangle().fill(Paint.line).frame(height: 1).accessibilityHidden(true)
  }
}

private struct SampleTime: View {
  let node: Node
  let now: Int64
  var body: some View {
    Text(Monitor.stamp(node.stamp, now: now))
      .font(.system(size: 11.5, weight: .medium)).monospacedDigit()
      .foregroundStyle(Paint.muted)
      .accessibilityLabel(tr("Measured ", "Замер ") + Monitor.stamp(node.stamp, now: now))
  }
}

private func measurement(_ value: Double?, _ unit: String) -> String {
  guard let value = value, value.isFinite, value >= 0 else { return "—" }
  return Monitor.number(value) + " " + unit
}

private struct Rack: View {
  let node: Node
  let now: Int64
  func gauge(_ label: String, _ value: Double?, _ color: Color) -> some View {
    VStack(spacing: 5) {
      HStack(spacing: 2) {
        Text(label).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Paint.muted)
        Spacer(minLength: 0)
        Text(Monitor.pct(value)).font(.system(size: 13, weight: .semibold)).monospacedDigit()
      }
      Bar(percent: value, color: color)
    }.frame(maxWidth: .infinity)
  }
  func probe(_ title: String, _ entry: Probe?) -> some View {
    let p = entry ?? Probe(name: title, status: .dim)
    return HStack(spacing: 7) {
      Indicator(tone: p.status, size: 6)
      Text(p.name).foregroundStyle(Paint.muted)
      Spacer(minLength: 0)
      Text(p.display).fontWeight(.medium).monospacedDigit()
        .foregroundStyle(p.status == .bad || p.status == .warn ? p.status.ink : Paint.text)
    }.font(.system(size: 13)).frame(height: 17)
      .accessibilityElement(children: .ignore).accessibilityLabel(
        "\(p.name) · \(p.display). \(p.status.description)")
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 7) {
        Image(systemName: "wifi.router").font(.system(size: 16, weight: .medium)).foregroundStyle(
          Paint.mint)
        Text(node.title).font(.system(size: 16, weight: .semibold))
        Indicator(tone: node.tone, size: 8)
        Spacer(minLength: 2)
        SampleTime(node: node, now: now)
      }.frame(height: 21)
      HStack(spacing: 16) {
        gauge("CPU", node.cpu, Paint.mint)
        gauge(tr("RAM", "ОЗУ"), node.ram, Paint.sky)
      }.padding(.top, 10)
      HStack(spacing: 6) {
        Label(Monitor.duration(node.uptime), systemImage: "clock")
          .accessibilityLabel(tr("Uptime ", "В работе ") + Monitor.duration(node.uptime))
        Spacer(minLength: 0)
        Text(measurement(node.ramMB, tr("MB", "МБ")))
      }.font(.system(size: 11.5, weight: .medium)).monospacedDigit()
        .foregroundStyle(Paint.muted).padding(.top, 6)
      Hairline().padding(.vertical, 9)
      VStack(spacing: 5) {
        probe(tr("Probe A", "Проба A"), node.primary)
        probe(tr("Probe B", "Проба B"), node.secondary)
        HStack(spacing: 7) {
          Indicator(tone: node.meshTone, size: 6)
          Text("Mesh").foregroundStyle(Paint.muted)
          Spacer(minLength: 0)
          Text(node.meshText).monospacedDigit().foregroundStyle(node.meshTone.ink).fontWeight(
            .semibold)
        }.font(.system(size: 13)).frame(height: 17)
      }
    }.padding(.horizontal, 14).frame(maxWidth: .infinity).frame(height: 182).modifier(CardBack())
  }
}

private struct Servers: View {
  let board: Board

  func row(_ n: Node) -> some View {
    HStack(spacing: 0) {
      HStack(spacing: 7) {
        Indicator(tone: n.tone)
        VStack(alignment: .leading, spacing: 2) {
          Text(n.title).font(.system(size: 13.5, weight: .semibold))
          SampleTime(node: n, now: board.now)
        }
      }.frame(width: 92, alignment: .leading)
      VStack(alignment: .leading, spacing: 6) {
        Text(Monitor.pct(n.cpu))
        Bar(percent: n.cpu, color: Paint.mint).frame(width: 46)
      }.frame(width: 61, alignment: .leading)
      VStack(alignment: .leading, spacing: 2) {
        Text(n.service == "Xray API" && n.ram == nil ? "Go heap" : Monitor.pct(n.ram))
        Text(measurement(n.ramMB, tr("MB", "МБ"))).font(.system(size: 11.5, weight: .medium))
          .foregroundStyle(Paint.muted)
      }.frame(width: 80, alignment: .leading)
      Text(measurement(n.freeGB, tr("GB", "ГБ"))).frame(width: 79, alignment: .leading)
      Text(Monitor.duration(n.uptime)).frame(width: 76, alignment: .leading)
      Text(n.tone == .bad ? n.tone.description : n.service ?? "—")
        .foregroundStyle(n.tone.ink).frame(maxWidth: .infinity, alignment: .trailing)
    }.font(.system(size: 12.5, weight: .medium)).monospacedDigit().frame(height: 41)
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        HStack(spacing: 5) {
          Image(systemName: "server.rack").foregroundStyle(Paint.sky)
          Text(tr("Server", "Сервер"))
        }.frame(width: 92, alignment: .leading)
        Text("CPU").frame(width: 61, alignment: .leading)
        Text(tr("RAM", "ОЗУ")).frame(width: 80, alignment: .leading)
        Text(tr("Free", "Свободно")).frame(width: 79, alignment: .leading)
        Text(tr("Uptime", "В работе")).frame(width: 76, alignment: .leading)
        Text(tr("Service", "Сервис")).frame(maxWidth: .infinity, alignment: .trailing)
      }.font(.system(size: 11.5, weight: .medium)).foregroundStyle(Paint.muted)
        .frame(height: 17).padding(.bottom, 4)
      row(board.node(.server1))
      Hairline()
      row(board.node(.server2))
      Hairline()
      row(board.node(.server3))
    }.padding(.horizontal, 14).frame(height: 166).modifier(CardBack())
  }
}

private struct Tunnel: View {
  let node: Node
  let now: Int64

  var body: some View {
    VStack(spacing: 7) {
      HStack(spacing: 8) {
        Image(systemName: "lock.shield").font(.system(size: 17, weight: .medium)).foregroundStyle(
          Paint.violet)
        Text(node.title).font(.system(size: 14.5, weight: .semibold))
        Indicator(tone: node.tone)
        SampleTime(node: node, now: now)
        Spacer(minLength: 6)
        Text(tr("Handshake", "Рукопожатие")).foregroundStyle(Paint.muted)
        Text(node.handshakeText).fontWeight(.semibold)
      }.font(.system(size: 12.5))
      HStack(spacing: 6) {
        Image(systemName: "arrow.up.right").foregroundStyle(Paint.violet)
        Text(tr("Sent", "Отправлено")).foregroundStyle(Paint.muted)
        Text(measurement(node.txKB, tr("KB", "КБ")))
        Spacer(minLength: 6)
        Image(systemName: "arrow.down.left").foregroundStyle(Paint.violet)
        Text(tr("Received", "Принято")).foregroundStyle(Paint.muted)
        Text(measurement(node.rxKB, tr("KB", "КБ")))
      }.font(.system(size: 12.5, weight: .medium))
    }.monospacedDigit().padding(.horizontal, 14).frame(height: 66).modifier(CardBack())
  }
}

private struct LocalStatus: View {
  let board: Board

  func capacity(_ n: Node) -> String {
    guard let free = n.freeGB, let total = n.totalGB else { return "—" }
    return Monitor.number(free) + " / " + measurement(total, tr("GB", "ГБ"))
  }
  func row<Details: View>(
    _ n: Node, icon: String, height: CGFloat,
    @ViewBuilder _ details: () -> Details
  ) -> some View {
    HStack(spacing: 0) {
      HStack(spacing: 8) {
        Image(systemName: icon).font(.system(size: 16, weight: .medium))
          .foregroundStyle(n.tone == .dim ? Paint.muted : Paint.sky).frame(width: 19)
        VStack(alignment: .leading, spacing: 2) {
          Text(n.title).font(.system(size: 13.5, weight: .semibold))
          HStack(spacing: 5) {
            Indicator(tone: n.tone)
            SampleTime(node: n, now: board.now)
          }
        }
      }.frame(width: 150, alignment: .leading)
      if n.tone == .dim {
        Text(Tone.dim.description).foregroundStyle(Paint.muted)
      } else {
        details()
      }
      Spacer(minLength: 0)
    }.font(.system(size: 12.5, weight: .medium)).monospacedDigit().frame(height: height)
  }
  func pair(_ title: String, _ value: String) -> some View {
    HStack(spacing: 4) {
      Text(title).foregroundStyle(Paint.muted)
      Text(value)
    }
  }
  // Fit each web line as a single string so the last reading cannot be squeezed out.
  func webLine(_ fields: [(String, Color)]) -> Text {
    var result = AttributedString()
    for (text, color) in fields {
      var part = AttributedString(text)
      part.foregroundColor = color
      result += part
    }
    return Text(result)
  }

  var body: some View {
    let web = board.node(.web)
    let lab = board.node(.lab)
    let mac = board.node(.mac)
    let disk = board.node(.disk)
    VStack(spacing: 0) {
      row(web, icon: "globe", height: 48) {
        VStack(alignment: .leading, spacing: 4) {
          webLine([
            (web.platform ?? "—", Paint.text),
            (
              web.http == "up" ? "  HTTP OK" : web.http == "down" ? "  HTTP ↓" : "  HTTP —",
              web.http == "up" ? Tone.good.ink : web.http == "down" ? Tone.bad.ink : Paint.muted
            ),
            ("  CPU ", Paint.muted), (Monitor.pct(web.cpu), Paint.text),
            (tr("  RAM ", "  ОЗУ "), Paint.muted), (Monitor.pct(web.ram), Paint.text),
          ]).font(.system(size: 12, weight: .medium))
          HStack(spacing: 5) {
            Image(systemName: "clock")
            webLine([
              (Monitor.duration(web.uptime), Paint.text),
              (tr("  Disk ", "  Диск "), Paint.muted), (Monitor.pct(web.disk), Paint.text),
              (tr("  Free ", "  Своб. "), Paint.muted), (capacity(web), Paint.text),
            ])
          }.font(.system(size: 11.5, weight: .medium))
        }
      }
      Hairline()
      row(lab, icon: "flask", height: 40) {
        HStack(spacing: 22) {
          pair(tr("Queued", "В очереди"), lab.queue.map(String.init) ?? "—")
          pair(tr("Failed", "Ошибок"), lab.failed.map(String.init) ?? "—")
            .foregroundStyle((lab.failed ?? 0) > 0 ? Tone.bad.ink : Paint.text)
          Spacer(minLength: 0)
          Text(lab.tone.description).foregroundStyle(lab.tone.ink)
        }
      }
      Hairline()
      row(mac, icon: "desktopcomputer", height: 40) {
        HStack(spacing: 22) {
          pair(tr("Cores", "Ядер"), mac.cores.map(String.init) ?? "—")
          pair(tr("Uptime", "В работе"), Monitor.duration(mac.uptime))
        }
      }
      Hairline()
      row(disk, icon: "externaldrive", height: 40) {
        HStack(spacing: 12) {
          pair(tr("Free", "Свободно"), capacity(disk))
          Spacer(minLength: 0)
          VStack(alignment: .trailing, spacing: 5) {
            pair(tr("Used", "Занято"), Monitor.pct(disk.disk))
            Bar(percent: disk.disk, color: disk.tone == .warn ? Tone.warn.ink : Paint.sky)
          }.frame(width: 94)
        }
      }
    }.padding(.horizontal, 14).frame(height: 184).modifier(CardBack())
  }
}

private struct BackupCard: View {
  let display: BackupDisplay

  private func timestamp(_ seconds: Int64) -> String {
    let format = DateFormatter()
    format.locale = Monitor.displayLocale
    format.timeZone = .autoupdatingCurrent
    format.dateFormat = tr("MMM d, yyyy HH:mm", "dd.MM.yyyy HH:mm")
    return format.string(from: Date(timeIntervalSince1970: Double(seconds)))
  }

  private func storage(_ bytes: Int64) -> String {
    let scale: Double
    let unit: String
    switch bytes {
    case 0, 1_000_000_000..<10_000_000_000_000:
      scale = 1e9
      unit = tr("GB", "ГБ")
    case 1..<1_000:
      scale = 1
      unit = tr("B", "Б")
    case 1_000..<1_000_000:
      scale = 1e3
      unit = tr("KB", "КБ")
    case 1_000_000..<1_000_000_000:
      scale = 1e6
      unit = tr("MB", "МБ")
    default:
      scale = 1e12
      unit = tr("TB", "ТБ")
    }
    return (Double(bytes) / scale).formatted(.number.precision(.fractionLength(0...2)).locale(Monitor.displayLocale))
      + " " + unit
  }

  private func lastCopy(_ item: BackupSummary.Archive) -> String {
    if let last = item.last { return timestamp(last) }
    if item.bytes == nil { return tr("No archive", "Нет архива") }
    return tr("None completed", "Завершённых нет")
  }

  private func columns(_ title: String, _ size: String, _ count: String, _ last: String) -> some View {
    HStack(spacing: 5) {
      Text(title).frame(width: 132, alignment: .leading).help(title)
      Text(size).frame(width: 98, alignment: .trailing)
      Text(count).frame(width: 67, alignment: .trailing)
      Text(last).frame(maxWidth: .infinity, alignment: .trailing)
    }
  }

  private func warning(_ text: String) -> some View {
    HStack(spacing: 8) {
      Image(systemName: "exclamationmark.triangle")
      Text(tr("Backups", "Резервные копии")).fontWeight(.semibold)
      Spacer(minLength: 4)
      Text(text)
    }.font(.system(size: 13)).foregroundStyle(Tone.warn.ink)
  }

  private func readings(_ summary: BackupSummary, stale: Bool) -> some View {
    let measured = stale ? tr("Stale", "Данные устарели") : tr("Measured", "Замер")
    let used = tr("Used ", "Занято ") + storage(summary.usedBytes)
      + tr(" of ", " из ") + storage(summary.totalBytes)
    return VStack(alignment: .leading, spacing: 5) {
      HStack(spacing: 7) {
        Image(systemName: "clock.arrow.circlepath").foregroundStyle(Paint.sky)
        Text(tr("Backups", "Резервные копии")).font(.system(size: 14, weight: .semibold))
        Spacer(minLength: 3)
        Text(measured + " · " + timestamp(summary.at))
          .foregroundStyle(stale ? Tone.warn.ink : Paint.muted)
      }.frame(height: 17)
      HStack(spacing: 6) {
        Text(used).foregroundStyle(Paint.muted)
        Spacer(minLength: 2)
        Text(tr("Free ", "Свободно ") + storage(summary.freeBytes))
          .foregroundStyle(stale ? Paint.muted : Paint.mint)
      }.frame(height: 16)
      Bar(percent: Double(summary.usedBytes) / Double(summary.totalBytes) * 100,
          color: stale ? Paint.muted : Paint.sky)
      columns(tr("Device", "Устройство"), tr("Archive", "Архив"),
              tr("Copies", "Копий"), tr("Last completed", "Последняя копия"))
        .font(.system(size: 11.5, weight: .medium)).foregroundStyle(Paint.muted).frame(height: 14)
      ForEach(summary.archives) { item in
        let count = item.bytes == nil ? "—" : item.count.formatted(.number.locale(Monitor.displayLocale))
        columns(item.title, item.bytes.map(storage) ?? "—", count, lastCopy(item))
          .foregroundStyle(stale || item.bytes == nil ? Paint.muted : Paint.text)
          .frame(height: 16)
          .accessibilityElement(children: .combine)
      }
    }.font(.system(size: 12.5, weight: .medium)).monospacedDigit()
  }

  var body: some View {
    Group {
      switch display {
      case .hidden: EmptyView()
      case .invalid: warning(tr("Check backup fields in JSON", "Проверьте поля копий в JSON"))
      case .future: warning(tr("Measurement is in the future", "Замер датирован будущим"))
      case .measured(let summary, let stale): readings(summary, stale: stale)
      }
    }
    .padding(.horizontal, 14)
    .frame(height: PanelLayout(display).backupHeight)
    .modifier(CardBack())
  }
}

private struct Top: View {
  let board: Board
  let hovered: Bool
  var body: some View {
    HStack(spacing: 11) {
      PulseMark().frame(width: 41, height: 41)
      VStack(alignment: .leading, spacing: 5) {
        HStack(spacing: 8) {
          Text("Vasche Network Monitor").font(.system(size: 18, weight: .semibold))
          Spacer(minLength: 3)
          Text(board.source.label)
            .font(.system(size: 11, weight: .semibold)).foregroundStyle(
              board.source == .demo ? Paint.violet : Paint.mint
            )
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(
              Capsule().fill((board.source == .demo ? Paint.violet : Paint.mint).opacity(0.13)))
          Text(board.stamp)
            .font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(Paint.muted)
          Image(systemName: "arrow.clockwise").font(.system(size: 13, weight: .semibold))
            .foregroundStyle(hovered ? Paint.mint : Paint.muted)
        }
        HStack(spacing: 12) {
          if let p = board.issue {
            Indicator(tone: .warn)
            Text(p.message).foregroundStyle(Tone.warn.ink)
          } else {
            ForEach(Tone.allCases, id: \.rawValue) { t in
              let count = board.nodes.filter { $0.tone == t }.count
              HStack(spacing: 5) {
                Indicator(tone: t, size: 6)
                Text(t.description).foregroundStyle(Paint.muted)
                Text("\(count)").monospacedDigit().fontWeight(.semibold)
              }
            }
          }
          Spacer(minLength: 0)
        }.font(.system(size: 12)).frame(height: 15)
      }
    }.frame(height: 44)
  }
}

struct LargeCard: View {
  let board: Board
  var hovered = false

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Top(board: board, hovered: hovered).padding(.horizontal, 2).padding(.bottom, 2)
      HStack(spacing: 10) {
        Rack(node: board.node(.router1), now: board.now)
        Rack(node: board.node(.router2), now: board.now)
      }
      Servers(board: board)
      Tunnel(node: board.node(.tunnel), now: board.now)
      LocalStatus(board: board)
      if PanelLayout(board.backups).backupHeight > 0 { BackupCard(display: board.backups) }
    }
    .lineLimit(1).minimumScaleFactor(0.82)
    .padding(.horizontal, 16).frame(width: PanelLayout.width, height: PanelLayout(board.backups).height)
    .foregroundStyle(Paint.text)
    .background(
      LinearGradient(
        colors: [Color(red: 0.061, green: 0.098, blue: 0.134), Paint.canvas],
        startPoint: .topLeading, endPoint: .bottomTrailing)
    )
    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 26, style: .continuous)
        .strokeBorder(hovered ? Paint.mint.opacity(0.62) : Color.white.opacity(0.15), lineWidth: 1)
    )
    .environment(\.colorScheme, .dark)
  }
}
struct FittedCard: View {
  let board: Board
  var hovered = false
  var body: some View {
    GeometryReader { geo in
      let factor = min(geo.size.width / PanelLayout.width, geo.size.height / PanelLayout(board.backups).height)
      LargeCard(board: board, hovered: hovered)
        .scaleEffect(factor)
        .frame(width: geo.size.width, height: geo.size.height)
    }
  }
}
