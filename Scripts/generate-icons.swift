#!/usr/bin/env swift

import AppKit
import CoreGraphics
import Foundation

private struct IconSlot {
    let fileName: String
    let pixelSize: Int
    let logicalSize: Int
}

private let slots = [
    IconSlot(fileName: "appicon-16.png", pixelSize: 16, logicalSize: 16),
    IconSlot(fileName: "appicon-16@2x.png", pixelSize: 32, logicalSize: 16),
    IconSlot(fileName: "appicon-32.png", pixelSize: 32, logicalSize: 32),
    IconSlot(fileName: "appicon-32@2x.png", pixelSize: 64, logicalSize: 32),
    IconSlot(fileName: "appicon-128.png", pixelSize: 128, logicalSize: 128),
    IconSlot(fileName: "appicon-128@2x.png", pixelSize: 256, logicalSize: 128),
    IconSlot(fileName: "appicon-256.png", pixelSize: 256, logicalSize: 256),
    IconSlot(fileName: "appicon-256@2x.png", pixelSize: 512, logicalSize: 256),
    IconSlot(fileName: "appicon-512.png", pixelSize: 512, logicalSize: 512),
    IconSlot(fileName: "appicon-512@2x.png", pixelSize: 1_024, logicalSize: 512),
]

private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

private func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    let red = CGFloat((hex >> 16) & 0xff) / 255
    let green = CGFloat((hex >> 8) & 0xff) / 255
    let blue = CGFloat(hex & 0xff) / 255
    return CGColor(colorSpace: colorSpace, components: [red, green, blue, alpha])!
}

private func roundedRect(_ rect: CGRect, radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

private func cutCornerRect(_ rect: CGRect, cut: CGFloat) -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: rect.minX + cut, y: rect.minY))
    path.addLine(to: CGPoint(x: rect.maxX - cut, y: rect.minY))
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + cut))
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - cut))
    path.addLine(to: CGPoint(x: rect.maxX - cut, y: rect.maxY))
    path.addLine(to: CGPoint(x: rect.minX + cut, y: rect.maxY))
    path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - cut))
    path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + cut))
    path.closeSubpath()
    return path
}

private func drawBackground(in context: CGContext, logicalSize: Int, deviceScale: CGFloat) {
    let background = roundedRect(CGRect(x: 64, y: 64, width: 896, height: 896), radius: 216)

    if logicalSize > 32 {
        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: -18 * deviceScale),
            blur: (logicalSize >= 256 ? 30 : 16) * deviceScale,
            color: color(0x02030D, alpha: 0.62)
        )
        context.setFillColor(color(0x070A18))
        context.addPath(background)
        context.fillPath()
        context.restoreGState()

        context.saveGState()
        context.addPath(background)
        context.clip()
        let gradient = CGGradient(
            colorsSpace: colorSpace,
            colors: [color(0x080B1C), color(0x17103D), color(0x32105B)] as CFArray,
            locations: [0, 0.56, 1]
        )!
        context.drawLinearGradient(
            gradient,
            start: CGPoint(x: 110, y: 902),
            end: CGPoint(x: 914, y: 118),
            options: []
        )

        if logicalSize >= 128 {
            let cyanGlow = CGGradient(
                colorsSpace: colorSpace,
                colors: [color(0x00E5FF, alpha: 0.44), color(0x00E5FF, alpha: 0)] as CFArray,
                locations: [0, 1]
            )!
            context.drawRadialGradient(
                cyanGlow,
                startCenter: CGPoint(x: 238, y: 760),
                startRadius: 0,
                endCenter: CGPoint(x: 238, y: 760),
                endRadius: 520,
                options: [.drawsAfterEndLocation]
            )

            let magentaGlow = CGGradient(
                colorsSpace: colorSpace,
                colors: [color(0xFF2BD6, alpha: 0.34), color(0xFF2BD6, alpha: 0)] as CFArray,
                locations: [0, 1]
            )!
            context.drawRadialGradient(
                magentaGlow,
                startCenter: CGPoint(x: 812, y: 246),
                startRadius: 0,
                endCenter: CGPoint(x: 812, y: 246),
                endRadius: 470,
                options: [.drawsAfterEndLocation]
            )

        }
        context.restoreGState()

        let frame = cutCornerRect(CGRect(x: 146, y: 146, width: 732, height: 732), cut: 74)
        context.saveGState()
        context.setFillColor(color(0x070A1A, alpha: 0.38))
        context.addPath(frame)
        context.fillPath()
        context.setStrokeColor(color(0x64F3FF, alpha: 0.76))
        context.setLineWidth(logicalSize >= 256 ? 12 : 16)
        context.addPath(frame)
        context.strokePath()
        context.setStrokeColor(color(0xFF46DE, alpha: 0.76))
        context.setLineWidth(logicalSize >= 256 ? 8 : 12)
        context.move(to: CGPoint(x: 878, y: 330))
        context.addLine(to: CGPoint(x: 878, y: 804))
        context.addLine(to: CGPoint(x: 804, y: 878))
        context.addLine(to: CGPoint(x: 620, y: 878))
        context.strokePath()
        context.restoreGState()
    } else {
        context.setFillColor(color(0x15103D))
        context.addPath(background)
        context.fillPath()
    }
}

private func drawTinyMark(in context: CGContext, logicalSize: Int) {
    let unit: CGFloat = 64
    let cursor = CGMutablePath()
    cursor.move(to: CGPoint(x: 3 * unit, y: 2.4 * unit))
    cursor.addLine(to: CGPoint(x: 3 * unit, y: 12.6 * unit))
    cursor.addLine(to: CGPoint(x: 5.4 * unit, y: 10.2 * unit))
    cursor.addLine(to: CGPoint(x: 7 * unit, y: 13.8 * unit))
    cursor.addLine(to: CGPoint(x: 8.6 * unit, y: 13.1 * unit))
    cursor.addLine(to: CGPoint(x: 7 * unit, y: 9.6 * unit))
    cursor.addLine(to: CGPoint(x: 9.9 * unit, y: 9.1 * unit))
    cursor.closeSubpath()

    context.setFillColor(color(0xD9FBFF))
    context.addPath(cursor)
    context.fillPath()

    let rails: [CGRect] = logicalSize <= 16
        ? [
            CGRect(x: 9.5 * unit, y: 3.8 * unit, width: 4.1 * unit, height: 1.35 * unit),
            CGRect(x: 10.5 * unit, y: 6.3 * unit, width: 3.1 * unit, height: 1.35 * unit),
        ]
        : [
            CGRect(x: 9.3 * unit, y: 3.7 * unit, width: 4.5 * unit, height: 1.45 * unit),
            CGRect(x: 10.1 * unit, y: 6.1 * unit, width: 3.7 * unit, height: 1.45 * unit),
            CGRect(x: 11 * unit, y: 8.5 * unit, width: 2.8 * unit, height: 1.45 * unit),
        ]
    let railColors = [color(0x00E5FF), color(0xD9FBFF), color(0xFF2BD6)]
    for (index, rail) in rails.enumerated() {
        context.setFillColor(railColors[index])
        context.addPath(roundedRect(rail, radius: rail.height / 2))
        context.fillPath()
    }
}

private func drawFullMark(in context: CGContext, logicalSize: Int, deviceScale: CGFloat) {
    let railRects = [
        CGRect(x: 552, y: 286, width: 236, height: 62),
        CGRect(x: 574, y: 426, width: 214, height: 62),
        CGRect(x: 596, y: 566, width: 192, height: 62),
    ]

    context.saveGState()
    if logicalSize >= 256 {
        context.setShadow(
            offset: CGSize(width: 0, height: -14 * deviceScale),
            blur: 28 * deviceScale,
            color: color(0x00E5FF, alpha: 0.64)
        )
    }
    for (index, rect) in railRects.enumerated() {
        let railColor = [color(0x00E5FF), color(0xD9FBFF), color(0xFF2BD6)][index]
        context.setFillColor(railColor)
        context.addPath(cutCornerRect(rect, cut: 16))
        context.fillPath()
        let nodeSize: CGFloat = 52
        let node = CGRect(x: rect.maxX + 20, y: rect.midY - nodeSize / 2, width: nodeSize, height: nodeSize)
        context.addPath(cutCornerRect(node, cut: 9))
        context.fillPath()
    }
    context.restoreGState()

    let cursor = CGMutablePath()
    cursor.move(to: CGPoint(x: 206, y: 190))
    cursor.addLine(to: CGPoint(x: 206, y: 704))
    cursor.addLine(to: CGPoint(x: 335, y: 575))
    cursor.addLine(to: CGPoint(x: 424, y: 780))
    cursor.addLine(to: CGPoint(x: 509, y: 743))
    cursor.addLine(to: CGPoint(x: 421, y: 540))
    cursor.addLine(to: CGPoint(x: 590, y: 520))
    cursor.closeSubpath()

    context.saveGState()
    if logicalSize >= 128 {
        context.setShadow(
            offset: CGSize(width: 0, height: -14 * deviceScale),
            blur: (logicalSize >= 256 ? 30 : 14) * deviceScale,
            color: color(0x00E5FF, alpha: 0.72)
        )
    }
    context.addPath(cursor)
    context.clip()
    let cursorGradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [color(0xFFFFFF), color(0x8AF7FF), color(0x00E5FF)] as CFArray,
        locations: [0, 0.52, 1]
    )!
    context.drawLinearGradient(
        cursorGradient,
        start: CGPoint(x: 210, y: 760),
        end: CGPoint(x: 550, y: 250),
        options: []
    )
    context.restoreGState()

    context.setStrokeColor(color(0xFFFFFF, alpha: 0.86))
    context.setLineWidth(logicalSize >= 256 ? 8 : 12)
    context.addPath(cursor)
    context.strokePath()
}

private enum Style: String {
    case moonlight = "Moonlight", aurora = "Aurora", pine = "Pine", sunset = "Sunset"
}

private func drawIcon(in context: CGContext, logicalSize: Int, deviceScale: CGFloat, style: Style) {
    if style == .aurora {
        drawBackground(in: context, logicalSize: logicalSize, deviceScale: deviceScale)
        if logicalSize <= 32 {
            drawTinyMark(in: context, logicalSize: logicalSize)
        } else {
            drawFullMark(in: context, logicalSize: logicalSize, deviceScale: deviceScale)
        }
        return
    }
    let moonlight = style == .moonlight
    let pine = style == .pine
    let shadowColor: UInt32 = moonlight ? 0x174696 : (pine ? 0x003B39 : 0x721130)
    let tiny = logicalSize <= 32
    let tile = roundedRect(CGRect(x: 64, y: 64, width: 896, height: 896), radius: 216)
    func gradient(_ path: CGPath, colors: [CGColor], start: CGPoint, end: CGPoint) {
        context.saveGState()
        context.addPath(path)
        context.clip()
        let ramp = CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: nil)!
        context.drawLinearGradient(ramp, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        context.restoreGState()
    }
    func shadow(_ path: CGPath, opacity: CGFloat) {
        guard !tiny else { return }
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -12 * deviceScale), blur: 21 * deviceScale,
                          color: color(shadowColor, alpha: opacity))
        context.addPath(path)
        context.setFillColor(color(moonlight ? 0xD3E6FA : shadowColor))
        context.fillPath()
        context.restoreGState()
    }
    shadow(tile, opacity: 0.32)
    let sky: [UInt32]
    if moonlight {
        sky = [0xFFFFFF, 0xE0EFFF, 0xB3CBE9]
    } else if pine {
        sky = [0x77D6BC, 0x128676, 0x003D3D]
    } else {
        sky = [0xFFB85D, 0xF05A4B, 0x94224C]
    }
    gradient(tile, colors: sky.map { color($0) },
             start: CGPoint(x: 320, y: 80), end: CGPoint(x: 640, y: 960))
    if !tiny {
        context.saveGState()
        context.addPath(tile)
        context.clip()
        if moonlight {
            let arc = CGPath(ellipseIn: CGRect(x: -190, y: 424, width: 1260, height: 1060), transform: nil)
            gradient(arc, colors: [color(0xFFFFFF, alpha: 0.90), color(0xD1E5FF, alpha: 0.26)],
                     start: CGPoint(x: 430, y: 424), end: CGPoint(x: 570, y: 970))
        } else if pine {
            // Two overlapping mountain ridges, kept behind the pointer.
            for (offset, shade) in [(0, 0x086E63 as UInt32), (162, 0x004B4B as UInt32)] {
                let ridge = CGMutablePath()
                ridge.move(to: CGPoint(x: 40, y: 348 + offset))
                for (x, y) in [(320, 513), (480, 470), (630, 578), (868, 378), (970, 444)] {
                    ridge.addLine(to: CGPoint(x: x, y: y + offset))
                }
                ridge.addLine(to: CGPoint(x: 970, y: 980))
                ridge.addLine(to: CGPoint(x: 40, y: 980))
                ridge.closeSubpath()
                gradient(ridge, colors: [color(shade), color(0x81E7B2, alpha: 0.4)],
                         start: CGPoint(x: 660, y: 442 + offset), end: CGPoint(x: 320, y: 980))
            }
        } else {
            let sun = CGPath(ellipseIn: CGRect(x: 570, y: -34, width: 496, height: 496), transform: nil)
            gradient(sun, colors: [color(0xFFF6B2, alpha: 0.9), color(0xFFA05E, alpha: 0.15)],
                     start: CGPoint(x: 670, y: 0), end: CGPoint(x: 700, y: 460))
            for (x, y) in [(-360, 660), (368, 578)] {
                let hill = CGPath(ellipseIn: CGRect(x: x, y: y, width: 1140, height: 790), transform: nil)
                gradient(hill, colors: [color(0x8E1B50, alpha: 0.66), color(0xFC8460, alpha: 0.4)],
                         start: CGPoint(x: 500, y: y), end: CGPoint(x: 560, y: 980))
            }
        }
        context.restoreGState()
        context.setStrokeColor(color(0xFFFFFF, alpha: 0.75))
        context.setLineWidth(10)
        context.addPath(tile)
        context.strokePath()
    }

    let mark = CGMutablePath()
    mark.move(to: CGPoint(x: 222, y: 202))
    for (x, y) in [(222, 719), (350, 592), (441, 800), (544, 755), (453, 553), (616, 534)] {
        mark.addLine(to: CGPoint(x: x, y: y))
    }
    mark.closeSubpath()
    for (index, x) in [486, 612, 716].enumerated() {
        let rail = CGRect(x: x, y: 246 + index * 133, width: 824 - x, height: tiny ? 82 : 72)
        mark.addPath(roundedRect(rail, radius: rail.height / 2))
    }
    shadow(mark, opacity: moonlight ? 0.28 : 0.55)
    let ink = moonlight ? [color(0x45BDFF), color(0x087CFF), color(0x1544C4)]
        : [color(0xFFFFFF), color(0xFFFFFF), color(pine ? 0xBEFFE6 : 0xFFE1A6)]
    gradient(mark, colors: ink,
             start: CGPoint(x: 250, y: 180), end: CGPoint(x: 522, y: 790))
    context.setStrokeColor(color(moonlight ? 0x075AC4 : 0xFFFFFF, alpha: tiny ? 1 : 0.65))
    context.setLineJoin(.round)
    context.setLineWidth(tiny ? 24 : 9)
    context.addPath(mark)
    context.strokePath()
}

private func renderIcon(pixelSize: Int, logicalSize: Int, style: Style) -> CGImage {
    let context = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: pixelSize * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setShouldAntialias(true)
    context.setAllowsAntialiasing(true)
    context.translateBy(x: 0, y: CGFloat(pixelSize))
    let scale = CGFloat(pixelSize) / 1_024
    context.scaleBy(x: scale, y: -scale)

    drawIcon(in: context, logicalSize: logicalSize, deviceScale: scale, style: style)
    return context.makeImage()!
}

private func validateClearEdges(of image: CGImage, fileName: String) {
    let bitmap = NSBitmapImageRep(cgImage: image)
    let maxX = bitmap.pixelsWide - 1
    let maxY = bitmap.pixelsHigh - 1
    let horizontalEdgesAreClear = (0...maxX).allSatisfy { x in
        bitmap.colorAt(x: x, y: 0)?.alphaComponent == 0
            && bitmap.colorAt(x: x, y: maxY)?.alphaComponent == 0
    }
    let verticalEdgesAreClear = (0...maxY).allSatisfy { y in
        bitmap.colorAt(x: 0, y: y)?.alphaComponent == 0
            && bitmap.colorAt(x: maxX, y: y)?.alphaComponent == 0
    }
    precondition(
        horizontalEdgesAreClear && verticalEdgesAreClear,
        "图标阴影触及画布边缘：\(fileName)"
    )
}

private let scriptURL = URL(fileURLWithPath: #filePath)
private let projectURL = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
private let outputURL = projectURL
    .appendingPathComponent("RightClickAssistant/Assets.xcassets/AppIcon.appiconset", isDirectory: true)

try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)
private func writeIcon(pixelSize: Int, logicalSize: Int, style: Style, to url: URL) throws {
    let image = renderIcon(pixelSize: pixelSize, logicalSize: logicalSize, style: style)
    validateClearEdges(of: image, fileName: url.lastPathComponent)
    let representation = NSBitmapImageRep(cgImage: image)
    guard let data = representation.representation(using: .png, properties: [:]) else {
        fatalError("无法编码图标：\(url.lastPathComponent)")
    }
    try data.write(to: url, options: .atomic)
}

for slot in slots {
    try writeIcon(pixelSize: slot.pixelSize, logicalSize: slot.logicalSize, style: .moonlight,
                  to: outputURL.appendingPathComponent(slot.fileName))
}

for style in [Style.aurora, .pine, .sunset] {
    for (folder, size) in [("RightClickAssistant/Assets.xcassets/\(style.rawValue)Icon.imageset", 512),
                           ("Shared/MenuIcons.xcassets/\(style.rawValue)Mark.imageset", 16)] {
        for scale in 1...2 {
            let name = scale == 1 ? "icon.png" : "icon@2x.png"
            let url = projectURL.appendingPathComponent(folder).appendingPathComponent(name)
            try writeIcon(pixelSize: size * scale, logicalSize: size, style: style, to: url)
        }
    }
}
print("已生成月白应用图标和极光、松岚、落霞应用及菜单图标")
