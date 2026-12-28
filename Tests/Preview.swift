import AppKit
import SwiftUI

// Render only the shipped views using synthetic data, never the active desktop.
@main
struct RenderPreview {
  @MainActor static func write<V: View>(_ view: V, to path: String) throws {
    let renderer = ImageRenderer(content: view)
    renderer.scale = 2
    guard let image = renderer.cgImage,
      let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { throw InputError.unavailable }
    try png.write(to: URL(fileURLWithPath: path), options: .atomic)
  }

  @MainActor static func main() throws {
    let fixture = URL(fileURLWithPath: "Examples/demo.json")
    let reference: Int64 = 1_700_003_400
    let sample = try Input.load(source: .demo, file: nil, demo: fixture, now: reference)
    let board = Board(sample, now: reference, source: .demo)
    if CommandLine.arguments.contains("--setup") {
      try write(SetupCard { _ in }, to: tr("docs/setup.png", "docs/setup.ru.png"))
    } else {
      try write(LargeCard(board: board), to: tr("docs/preview.png", "docs/preview.ru.png"))
    }
  }
}
