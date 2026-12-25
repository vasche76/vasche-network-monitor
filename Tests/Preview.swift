import AppKit
import SwiftUI

// Render the shipped view against the fixture, never the active desktop.
@main
struct RenderPreview {
  @MainActor static func main() throws {
    let fixture = URL(fileURLWithPath: "Examples/demo.json")
    let reference: Int64 = 1_700_003_400
    let sample = try Input.load(source: .demo, file: nil, demo: fixture, now: reference)
    let board = Board(sample, now: reference, source: .demo)
    let renderer = ImageRenderer(content: LargeCard(board: board))
    renderer.scale = 2
    guard let image = renderer.cgImage,
      let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { throw InputError.unavailable }
    try png.write(to: URL(fileURLWithPath: "docs/preview.png"), options: .atomic)
  }
}
