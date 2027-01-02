import SwiftUI

/// Keep the skyline in the toolbar and the foreground at the foot of the window.
/// The central area stays quiet behind the list, even when the window is resized.
struct LandscapeBackdrop: View {
    enum Scene { case pine, sunset }
    let scene: Scene
    let dark: Bool
    let thumbnail: Bool

    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            // Give the skyline enough room to stay legible in a menu row.
            let band = thumbnail ? h * 0.82 : min(h * 0.21, 142)
            let pine = scene == .pine
            func tone(_ light: UInt32, _ night: UInt32) -> Color {
                Color(rgb: dark ? night : light)
            }
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: w * x, y: band * y)
            }
            let bounds = Path(CGRect(origin: .zero, size: size))
            let sky = pine ? tone(0xADDBD6, 0x0D303F) : tone(0xF3B5B9, 0x371E40)
            let haze = pine ? tone(0xF5F9E7, 0x477D79) : tone(0xFFE9BA, 0xA14F55)
            let lake = pine ? tone(0xCAE6E1, 0x123835) : tone(0xFFE1D0, 0x48283B)
            context.fill(bounds, with: .linearGradient(
                Gradient(colors: [sky, haze, lake]), startPoint: .zero, endPoint: point(0, 1.35)
            ))

            let sun = point(0.55, pine ? 0.31 : 0.35)
            let radius = band * (pine ? 0.113 : 0.17)
            let light = pine ? tone(0xFFFFED, 0xCDFFEF) : tone(0xFFF9D1, 0xFFBC74)
            context.fill(bounds, with: .radialGradient(
                Gradient(colors: [light.opacity(0.66), light.opacity(0)]),
                center: sun, startRadius: 0, endRadius: radius * 4
            ))
            context.fill(Path(ellipseIn: CGRect(x: sun.x - radius, y: sun.y - radius,
                                               width: 2 * radius, height: 2 * radius)), with: .color(light))

            // Light catching thin banks of cloud.
            for (x, y, length) in [(0.39, 0.13, 0.1), (0.47, 0.46, 0.07), (0.58, 0.29, 0.08), (0.61, 0.25, 0.09)] {
                context.fill(Path(ellipseIn: CGRect(x: w * x, y: band * y, width: w * length, height: band * 0.014)),
                             with: .color(light.opacity(0.5)))
            }

            func layer(_ edge: Path, top: CGFloat, bottom: CGFloat, from: Color, to: Color, trees: Path = Path()) {
                var body = edge
                body.addLine(to: CGPoint(x: w, y: h))
                body.addLine(to: CGPoint(x: 0, y: h))
                body.closeSubpath()
                body.addPath(trees)
                context.fill(body, with: .linearGradient(
                    Gradient(colors: [from, to]), startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: bottom)
                ))
            }

            if pine {
                let distant = tone(0x82BAB0, 0x22505A)
                let near = tone(0x529C90, 0x0E393D)
                var ridge = Path()
                ridge.addLines([
                    point(0, 0.71), point(0.12, 0.25), point(0.17, 0.53), point(0.21, 0.46),
                    point(0.35, 0.72), point(0.44, 0.48), point(0.47, 0.49), point(0.51, 0.41),
                    point(0.58, 0.64), point(0.64, 0.31), point(0.66, 0.34), point(0.72, 0.12),
                    point(0.84, 0.62), point(0.95, 0.2), point(1, 0.37)
                ])
                layer(ridge, top: 0, bottom: band * 0.8, from: distant, to: haze)
                var forest = Path()
                forest.addLines([
                    point(0, 0.27), point(0.15, 0.71), point(0.23, 0.46), point(0.32, 0.68),
                    point(0.38, 0.56), point(0.45, 0.78), point(0.52, 0.59), point(0.57, 0.72),
                    point(0.69, 0.43), point(0.77, 0.54), point(0.81, 0.4), point(0.89, 0.6), point(1, 0.27)
                ])
                layer(forest, top: band * 0.23, bottom: band * 1.1, from: near, to: lake)
            } else {
                let rose = tone(0xDE7775, 0x692D4A)
                var coast = Path()
                coast.move(to: point(0, 0.58))
                coast.addCurve(to: point(0.55, 0.49), control1: point(0.21, 0.06), control2: point(0.17, 0.66))
                coast.addCurve(to: point(1, 0.1), control1: point(0.76, 0.50), control2: point(0.8, 0.27))
                layer(coast, top: band * 0.12, bottom: band * 0.89, from: rose, to: lake)
                for i in 0..<8 {
                    let half = radius * (1.3 - CGFloat(i) * 0.13)
                    let x = sun.x + sin(CGFloat(i) * 5) * radius * 0.21
                    let line = CGRect(x: x - half, y: band * (0.50 + CGFloat(i) * 0.052),
                                      width: half * 2, height: band * 0.016)
                    context.fill(Path(ellipseIn: line), with: .color(light.opacity(0.8)))
                }
            }

            let foot = min(h * 0.42, w * 0.38, 350)
            func base(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * w, y: h - foot * y) }
            let far = pine ? tone(0x7FBCA5, 0x22665E) : tone(0xFAAE77, 0xA95057)
            let front = pine ? tone(0x34776D, 0x082630) : tone(0xE47675, 0x602344)
            var slope = Path()
            slope.move(to: base(0, 1))
            slope.addCurve(to: base(1, 0.81), control1: base(0.37, -0.04), control2: base(0.6, -0.09))
            layer(slope, top: h - foot, bottom: h, from: far, to: lake)
            var edge = Path()
            if pine {
                // The same curve grounds every tree, independent of window size.
                func height(_ t: CGFloat) -> CGFloat {
                    0.04 + 0.43 * pow(2 * t - 1, 4) + 0.076 * exp(-pow((t - 0.6) * 13, 2))
                }
                let steps = max(20, Int(w / 9))
                let ridge = (0...steps).map { i -> CGPoint in
                    let t = CGFloat(i) / CGFloat(steps)
                    return base(t, height(t))
                }
                edge.addLines(ridge)
                var trees = Path()
                for (i, root) in ridge.enumerated() {
                    let t = CGFloat(i) / CGFloat(steps)
                    let grove = exp(-pow((t - 0.58) * 16, 2)) + pow(2 * t - 1, 4)
                    let tree = foot * (0.01 + grove * (0.11 + 0.068 * cos(2.7 * CGFloat(i))))
                    guard tree > 5 else { continue }
                    func branch(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                        CGPoint(x: root.x + x * tree, y: root.y - y * tree)
                    }
                    trees.addLines([
                        branch(0, 1), branch(0.13, 0.58), branch(0.07, 0.62),
                        branch(0.19, 0.30), branch(0.10, 0.34), branch(0.24, -0.03),
                        branch(-0.24, -0.03), branch(-0.10, 0.34), branch(-0.19, 0.30),
                        branch(-0.07, 0.62), branch(-0.13, 0.58)
                    ])
                    trees.closeSubpath()
                }
                layer(edge, top: h - foot * 0.36, bottom: h, from: far, to: front, trees: trees)
            } else {
                edge.move(to: base(0, 0.46))
                edge.addCurve(to: base(0.36, 0.04), control1: base(0.1, 0.1), control2: base(0.18, 0.04))
                edge.addCurve(to: base(1, 0.42), control1: base(0.65, 0.04), control2: base(0.72, 0.45))
                layer(edge, top: h - foot * 0.43, bottom: h, from: front, to: far)
                context.stroke(edge, with: .color(light.opacity(0.45)), lineWidth: 1)
            }
        }
    }
}
