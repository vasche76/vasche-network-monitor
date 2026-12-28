import CoreGraphics
import Foundation

/// The original ten rows use exactly the same space when backups are omitted.
struct PanelLayout {
  static let width: CGFloat = 520
  let backupHeight: CGFloat
  var height: CGFloat { 716 + (backupHeight == 0 ? 0 : 10 + backupHeight) }

  init(_ backups: BackupDisplay) {
    switch backups {
    case .hidden: backupHeight = 0
    case .invalid, .future: backupHeight = 48
    case .measured(let summary, _): backupHeight = 90 + CGFloat(summary.archives.count) * 21
    }
  }

  func size(in screen: CGRect, enlarged: Bool) -> CGSize {
    let factor = min(enlarged ? 1.16 : 1.0,
      max(1, screen.width - 32) / Self.width, max(1, screen.height - 32) / height)
    return CGSize(width: Self.width * factor, height: height * factor)
  }

  // Keep the top right corner steady when the panel gains or loses a section.
  func frame(
    in screen: CGRect, enlarged: Bool, origin: CGPoint? = nil, previous: CGRect? = nil
  ) -> CGRect {
    let size = size(in: screen, enlarged: enlarged)
    let x = origin?.x ?? ((previous?.maxX ?? (screen.maxX - 24)) - size.width)
    let y = origin?.y ?? ((previous?.maxY ?? (screen.maxY - 24)) - size.height)
    return CGRect(
      x: max(screen.minX, min(x, screen.maxX - size.width)),
      y: max(screen.minY, min(y, screen.maxY - size.height)),
      width: size.width, height: size.height)
  }
}
