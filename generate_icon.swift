import Cocoa

func createIcon() {
    let size = NSSize(width: 1024, height: 1024)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: 1024,
        pixelsHigh: 1024,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    let cg = context.cgContext

    // 1. Vẽ bóng đổ cho biểu tượng
    let squircleRect = NSRect(x: 100, y: 100, width: 824, height: 824)
    let path = NSBezierPath(roundedRect: squircleRect, xRadius: 185, yRadius: 185)

    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -20), blur: 40, color: NSColor.black.withAlphaComponent(0.45).cgColor)
    NSColor(calibratedRed: 0.08, green: 0.10, blue: 0.18, alpha: 1.0).setFill()
    path.fill()
    cg.restoreGState()

    // 2. Vẽ nền Gradient màu sắc rực rỡ (Cyan -> Electric Blue -> Deep Purple/Midnight)
    cg.saveGState()
    path.addClip()

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let gradColors = [
        NSColor(calibratedRed: 0.06, green: 0.72, blue: 0.95, alpha: 1.0).cgColor, // Bright Cyan
        NSColor(calibratedRed: 0.15, green: 0.35, blue: 0.95, alpha: 1.0).cgColor, // Electric Blue
        NSColor(calibratedRed: 0.32, green: 0.12, blue: 0.75, alpha: 1.0).cgColor, // Royal Violet
        NSColor(calibratedRed: 0.08, green: 0.06, blue: 0.22, alpha: 1.0).cgColor  // Midnight Base
    ] as CFArray
    let gradLocations: [CGFloat] = [0.0, 0.40, 0.75, 1.0]
    let bgGradient = CGGradient(colorsSpace: colorSpace, colors: gradColors, locations: gradLocations)!
    cg.drawLinearGradient(bgGradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

    // Lớp lưới ánh sáng tinh tế phía trên
    let glowColors = [
        NSColor.white.withAlphaComponent(0.25).cgColor,
        NSColor.white.withAlphaComponent(0.0).cgColor
    ] as CFArray
    let topGlow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0])!
    cg.drawRadialGradient(topGlow, startCenter: CGPoint(x: 512, y: 880), startRadius: 0, endCenter: CGPoint(x: 512, y: 880), endRadius: 400, options: [])

    // 3. Vẽ Chuột đa nhiệm (Stylized Mouse) ở giữa
    let mouseRect = NSRect(x: 362, y: 260, width: 300, height: 500)
    let mouseBody = NSBezierPath(roundedRect: mouseRect, xRadius: 130, yRadius: 130)

    // Đổ bóng cho thân chuột
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -12), blur: 30, color: NSColor.black.withAlphaComponent(0.55).cgColor)
    NSColor(calibratedWhite: 0.12, alpha: 0.95).setFill()
    mouseBody.fill()
    cg.restoreGState()

    // Thân chuột với Gradient kim loại cao cấp
    cg.saveGState()
    mouseBody.addClip()
    let mouseColors = [
        NSColor(calibratedWhite: 0.98, alpha: 1.0).cgColor,
        NSColor(calibratedWhite: 0.82, alpha: 1.0).cgColor,
        NSColor(calibratedWhite: 0.25, alpha: 1.0).cgColor,
        NSColor(calibratedWhite: 0.08, alpha: 1.0).cgColor
    ] as CFArray
    let mouseGrad = CGGradient(colorsSpace: colorSpace, colors: mouseColors, locations: [0.0, 0.35, 0.75, 1.0])!
    cg.drawLinearGradient(mouseGrad, start: CGPoint(x: 512, y: 760), end: CGPoint(x: 512, y: 260), options: [])

    // Rãnh phân tách nút chuột trái / phải tinh tế
    let seamPath = NSBezierPath()
    seamPath.move(to: NSPoint(x: 512, y: 760))
    seamPath.line(to: NSPoint(x: 512, y: 550))
    seamPath.lineWidth = 4
    NSColor(calibratedWhite: 0.35, alpha: 0.8).setStroke()
    seamPath.stroke()

    // Con lăn thông minh (SmartWheel) phát sáng Cyan
    let wheelRect = NSRect(x: 494, y: 580, width: 36, height: 95)
    let wheelPath = NSBezierPath(roundedRect: wheelRect, xRadius: 16, yRadius: 16)
    NSColor(calibratedRed: 0.02, green: 0.08, blue: 0.16, alpha: 0.9).setFill()
    wheelPath.fill()

    let wheelCoreRect = NSRect(x: 501, y: 595, width: 22, height: 65)
    let wheelCore = NSBezierPath(roundedRect: wheelCoreRect, xRadius: 10, yRadius: 10)
    NSColor(calibratedRed: 0.08, green: 0.85, blue: 0.98, alpha: 1.0).setFill()
    wheelCore.fill()

    cg.restoreGState()

    // 4. Các vòng sóng cử chỉ Magic Mouse (Fluid Swipe Waves) phát sáng rực rỡ ở 2 bên
    func drawGestureArc(center: CGPoint, radius: CGFloat, startAngle: CGFloat, endAngle: CGFloat, alpha: CGFloat) {
        let arc = NSBezierPath()
        arc.appendArc(withCenter: center, radius: radius, startAngle: startAngle, endAngle: endAngle)
        arc.lineWidth = 14
        arc.lineCapStyle = .round
        NSColor(calibratedRed: 0.15, green: 0.95, blue: 1.0, alpha: alpha).setStroke()
        arc.stroke()
    }

    // Sóng vuốt sang trái (Space Left)
    drawGestureArc(center: CGPoint(x: 360, y: 510), radius: 100, startAngle: 120, endAngle: 240, alpha: 0.85)
    drawGestureArc(center: CGPoint(x: 360, y: 510), radius: 145, startAngle: 130, endAngle: 230, alpha: 0.55)
    drawGestureArc(center: CGPoint(x: 360, y: 510), radius: 190, startAngle: 140, endAngle: 220, alpha: 0.30)

    // Sóng vuốt sang phải (Space Right)
    drawGestureArc(center: CGPoint(x: 664, y: 510), radius: 100, startAngle: -60, endAngle: 60, alpha: 0.85)
    drawGestureArc(center: CGPoint(x: 664, y: 510), radius: 145, startAngle: -50, endAngle: 50, alpha: 0.55)
    drawGestureArc(center: CGPoint(x: 664, y: 510), radius: 190, startAngle: -40, endAngle: 40, alpha: 0.30)

    // 5. Huy hiệu "PRO" vàng ánh kim sang trọng ở góc dưới
    let badgeRect = NSRect(x: 432, y: 155, width: 160, height: 50)
    let badgePath = NSBezierPath(roundedRect: badgeRect, xRadius: 25, yRadius: 25)

    let badgeColors = [
        NSColor(calibratedRed: 1.00, green: 0.82, blue: 0.20, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.95, green: 0.60, blue: 0.10, alpha: 1.0).cgColor
    ] as CFArray
    let badgeGrad = CGGradient(colorsSpace: colorSpace, colors: badgeColors, locations: [0.0, 1.0])!

    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -4), blur: 15, color: NSColor.black.withAlphaComponent(0.4).cgColor)
    badgePath.fill()
    cg.restoreGState()

    cg.saveGState()
    badgePath.addClip()
    cg.drawLinearGradient(badgeGrad, start: CGPoint(x: 512, y: 205), end: CGPoint(x: 512, y: 155), options: [])
    cg.restoreGState()

    let proText = "PRO" as NSString
    let font = NSFont.systemFont(ofSize: 32, weight: .black)
    let textAttrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: NSColor(calibratedRed: 0.15, green: 0.08, blue: 0.0, alpha: 1.0)
    ]
    let textSize = proText.size(withAttributes: textAttrs)
    let textPoint = NSPoint(x: 512 - (textSize.width / 2), y: 180 - (textSize.height / 2))
    proText.draw(at: textPoint, withAttributes: textAttrs)

    // Viền sáng tinh tế cho cả Squircle
    path.lineWidth = 3
    NSColor.white.withAlphaComponent(0.20).setStroke()
    path.stroke()

    cg.restoreGState()
    NSGraphicsContext.restoreGraphicsState()

    // 6. Lưu file 1024x1024 PNG
    let pngData = rep.representation(using: .png, properties: [:])!
    let projectDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
    let iconsetDir = "\(projectDir)/AppIcon.iconset"

    let fm = FileManager.default
    try? fm.createDirectory(atPath: iconsetDir, withIntermediateDirectories: true)

    let baseImage = NSImage(data: pngData)!

    let sizes: [(name: String, px: Int)] = [
        ("icon_16x16.png", 16),
        ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32),
        ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128),
        ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256),
        ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512),
        ("icon_512x512@2x.png", 1024)
    ]

    for item in sizes {
        let destRect = NSRect(x: 0, y: 0, width: item.px, height: item.px)
        let newRep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: item.px,
            pixelsHigh: item.px,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: newRep)
        baseImage.draw(in: destRect, from: .zero, operation: .copy, fraction: 1.0)
        NSGraphicsContext.restoreGraphicsState()

        let data = newRep.representation(using: .png, properties: [:])!
        try? data.write(to: URL(fileURLWithPath: "\(iconsetDir)/\(item.name)"))
    }

    print("Generated all icon sizes in \(iconsetDir)")
}

createIcon()
