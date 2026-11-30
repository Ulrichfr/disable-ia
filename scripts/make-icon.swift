import CoreGraphics
import Foundation
import ImageIO

let output = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

for (pixels, name) in sizes {
    try png(size: pixels).write(to: output.appendingPathComponent(name))
}
print(output.path)

func png(size: Int) -> Data {
    let width = size
    let height = size
    guard let context = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fputs("contexte impossible\n", stderr)
        exit(1)
    }

    let scale = CGFloat(size)
    func fill(_ rect: CGRect, radius: CGFloat, color: CGColor) {
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.setFillColor(color)
        context.fillPath()
    }

    fill(
        CGRect(x: scale * 0.04, y: scale * 0.04, width: scale * 0.92, height: scale * 0.92),
        radius: scale * 0.22,
        color: CGColor(srgbRed: 0.12, green: 0.14, blue: 0.17, alpha: 1)
    )
    let card = CGRect(x: scale * 0.22, y: scale * 0.28, width: scale * 0.56, height: scale * 0.42)
    fill(card, radius: scale * 0.045, color: CGColor(srgbRed: 0.90, green: 0.88, blue: 0.82, alpha: 1))

    let center = CGPoint(x: card.maxX - scale * 0.11, y: card.minY + scale * 0.11)
    let radius = scale * 0.05
    context.beginPath()
    context.move(to: CGPoint(x: center.x, y: center.y + radius))
    context.addLine(to: CGPoint(x: center.x + radius * 0.45, y: center.y))
    context.addLine(to: CGPoint(x: center.x, y: center.y - radius))
    context.addLine(to: CGPoint(x: center.x - radius * 0.45, y: center.y))
    context.closePath()
    context.setFillColor(CGColor(srgbRed: 0.20, green: 0.46, blue: 0.95, alpha: 1))
    context.fillPath()

    context.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
    context.setLineWidth(max(2, scale * 0.035))
    context.setLineCap(.round)
    context.beginPath()
    context.move(to: CGPoint(x: scale * 0.30, y: scale * 0.32))
    context.addLine(to: CGPoint(x: scale * 0.70, y: scale * 0.70))
    context.strokePath()

    guard let image = context.makeImage() else {
        fputs("image impossible\n", stderr)
        exit(1)
    }
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else {
        fputs("destination impossible\n", stderr)
        exit(1)
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        fputs("encodage impossible\n", stderr)
        exit(1)
    }
    return data as Data
}
