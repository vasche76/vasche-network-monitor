import AppKit

// Reproducible, original app artwork. Render only drawing commands, never screen contents.
@main struct AppIcon {
  static func main() throws {
    let output = URL(fileURLWithPath: CommandLine.arguments[1])
    // ICNS image records at 1x and 2x, using lossless PNG payloads.
    let types = [16: ["icp4", "ic11"], 32: ["icp5", "ic12"], 128: ["ic07", "ic13"],
                 256: ["ic08", "ic14"], 512: ["ic09", "ic10"]]
    func block(_ tag: String, _ content: Data) -> Data {
      var length = UInt32(content.count + 8).bigEndian
      var result = Data(tag.utf8)
      withUnsafeBytes(of: &length) { result.append(contentsOf: $0) }
      result.append(content)
      return result
    }
    var records = Data()
    for size in [16, 32, 128, 256, 512] {
      for scale in [1, 2] {
        let n = size * scale
        let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                            space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
        let body = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                          cornerWidth: 188, cornerHeight: 188, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -15), blur: 29,
                      color: CGColor(gray: 0, alpha: 0.3))
        ctx.addPath(body)
        ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(body)
        ctx.clip()
        let bg = CGGradient(colorsSpace: rgb,
          colors: [CGColor(red: 0.12, green: 0.29, blue: 0.37, alpha: 1),
                   CGColor(red: 0.035, green: 0.066, blue: 0.12, alpha: 1)] as CFArray,
          locations: [0, 1])!
        ctx.drawLinearGradient(bg, start: CGPoint(x: 252, y: 924), end: CGPoint(x: 672, y: 100),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        if n >= 64 {
          ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.12))
          ctx.setLineWidth(4)
          for x in stride(from: 272, through: 752, by: 120) {
            ctx.move(to: CGPoint(x: x, y: 225))
            ctx.addLine(to: CGPoint(x: x, y: 799))
            ctx.move(to: CGPoint(x: 225, y: x))
            ctx.addLine(to: CGPoint(x: 799, y: x))
          }
          ctx.strokePath()
        }
        let mint = CGColor(red: 0.38, green: 0.96, blue: 0.81, alpha: 1)
        ctx.setStrokeColor(mint)
        ctx.setLineWidth(n <= 32 ? 65 : 52)
        ctx.addLines(between: [CGPoint(x: 231, y: 487), CGPoint(x: 340, y: 487),
                               CGPoint(x: 429, y: 708), CGPoint(x: 550, y: 301),
                               CGPoint(x: 641, y: 546), CGPoint(x: 792, y: 546)])
        ctx.strokePath()
        ctx.setFillColor(mint)
        for p in [CGPoint(x: 231, y: 487), CGPoint(x: 792, y: 546)] {
          ctx.fillEllipse(in: CGRect(x: p.x - 49, y: p.y - 49, width: 98, height: 98))
        }
        let bytes = NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
        records.append(block(types[size]![scale - 1], bytes))
      }
    }
    try block("icns", records).write(to: output, options: .atomic)
    guard let icon = NSImage(contentsOf: output), icon.isValid,
          icon.representations.contains(where: { $0.pixelsWide == 1024 }) else {
      throw CocoaError(.fileReadCorruptFile)
    }
  }
}
