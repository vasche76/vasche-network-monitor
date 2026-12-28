import SwiftUI

/// The chooser presents the same sources as the menu and never opens a connection.
struct SetupCard: View {
  let choose: (Source) -> Void
  @State private var hovered: Source?

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 14) {
        PulseMark().frame(width: 46, height: 46)
        VStack(alignment: .leading, spacing: 5) {
          Text(tr("Choose a data source", "Выберите источник данных"))
            .font(.system(size: 22, weight: .semibold))
          Text(tr("Switch anytime from the menu bar.", "Источник можно сменить в строке меню."))
            .font(.system(size: 13)).foregroundStyle(Paint.muted)
        }
      }.padding(.bottom, 22)
      VStack(spacing: 10) {
        option(.demo, "play.circle.fill", Paint.mint, tr("Try the demo", "Посмотреть демо"),
          tr("Explore ten devices and a sample backup volume.", "Десять вымышленных устройств и диск с копиями."))
        option(.mac, "desktopcomputer", Paint.sky, Source.mac.label,
          tr("See uptime, CPU cores and available disk space.", "Время работы, число ядер и свободное место на диске."))
        option(.file, "doc.text", Paint.violet, tr("Open a JSON snapshot…", "Открыть файл JSON…"),
          tr("The panel reads your local file every 15 seconds.", "Панель читает локальный файл каждые 15 секунд."))
      }
      Label(
        tr("The panel keeps your data on this Mac.", "Панель хранит данные на этом Mac."),
        systemImage: "lock.shield")
        .font(.system(size: 12.5)).foregroundStyle(Paint.muted).padding(.top, 20)
    }
    .padding(26).frame(width: 510, alignment: .leading)
    .foregroundStyle(Paint.text).background(Paint.canvas)
    .environment(\.colorScheme, .dark)
  }

  private func option(_ source: Source, _ symbol: String, _ tint: Color,
                      _ title: String, _ detail: String) -> some View {
    Button { choose(source) } label: {
      HStack(spacing: 13) {
        Image(systemName: symbol).font(.system(size: 21, weight: .medium))
          .foregroundStyle(tint).frame(width: 30)
        VStack(alignment: .leading, spacing: 5) {
          Text(title).font(.system(size: 15, weight: .semibold))
          Text(detail).font(.system(size: 12.5)).foregroundStyle(Paint.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 0)
        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
          .foregroundStyle(tint)
      }
      .padding(.horizontal, 15).padding(.vertical, 15)
      .background(RoundedRectangle(cornerRadius: 13).fill(hovered == source ? tint.opacity(0.13) : Paint.card))
      .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(hovered == source ? tint : Paint.line))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { inside in
      if inside { hovered = source } else if hovered == source { hovered = nil }
    }
    .accessibilityLabel(title)
    .accessibilityHint(detail)
  }
}
