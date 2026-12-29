import SwiftUI

/// An opaque, generated desktop behind the real panels, used only by --capture.
struct StudioWallpaper: View {
    enum Palette: String { case aurora, sunset, alpine }
    let palette: Palette

    var body: some View {
        Canvas { context, size in
            let sky: [UInt32]
            let peaks: [UInt32]
            let glow: [UInt32]
            switch palette {
            case .aurora:
                sky = [0x120841, 0x3423AA, 0x399DDD, 0x111862]
                peaks = [0xB846DC, 0x5232C1, 0x171467, 0x025287, 0x13134B, 0x070E37]
                glow = [0xC789FF, 0x20F9FF, 0xFF8EED]
            case .sunset:
                sky = [0x572776, 0xE65179, 0xFFBA76, 0x822D57]
                peaks = [0xEC8275, 0xC75266, 0x88245C, 0x592A69, 0x44195A, 0x2C123A]
                glow = [0xFFD399, 0xFFF3A8, 0xFFAD75]
            case .alpine:
                sky = [0xC8DAEC, 0xE3EAF1, 0xF8F6F2, 0xC4DBEF]
                peaks = [0xDBD9E2, 0xBDC7D3, 0xA7B7CA, 0x849CB5, 0x6885AA, 0x516583]
                glow = [0xFFFFFF, 0xFCFFFF, 0xD0ECFF]
            }
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: size.width * x, y: size.height * y)
            }
            let full = Path(CGRect(origin: .zero, size: size))
            context.fill(
                full,
                with: .linearGradient(
                    Gradient(colors: sky.map(Color.init(rgb:))),
                    startPoint: point(0.7, 0), endPoint: point(0.3, 1)))
            func halo(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: UInt32, _ alpha: Double) {
                context.fill(
                    full,
                    with: .radialGradient(
                        Gradient(colors: [Color(rgb: color).opacity(alpha), .clear]),
                        center: point(x, y), startRadius: 0, endRadius: size.width * r))
            }
            halo(0.07, 0.27, 0.45, glow[0], 0.95)
            halo(0.89, 0.23, 0.39, glow[1], 1)
            halo(0.27, 0.55, 0.45, glow[2], 1)
            // A diffusion band runs just inside each silhouette.
            func ridgeLight(_ path: Path, _ color: Color, _ width: CGFloat) {
                context.drawLayer { layer in
                    layer.addFilter(.blur(radius: width * 0.55))
                    layer.stroke(path, with: .color(color.opacity(0.53)), lineWidth: width)
                }
                context.stroke(path, with: .color(color.opacity(0.50)), lineWidth: 0.7)
            }
            var skyArc = Path()
            skyArc.move(to: point(0, 0.18))
            skyArc.addCurve(to: point(0.74, -0.06), control1: point(0.26, 0.19), control2: point(0.65, 0.1))
            ridgeLight(skyArc, Color(rgb: glow[0]), 18)
            // Two sweeping ridgelines, with progressively closer folds.
            let folds: [[CGFloat]] = [
                [0.24, 0.72, 0.16, 0.57, 0.68, 0.04],
                [0.46, 0.12, 0.16, 0.62, 0.76, 0.23],
                [0.73, 0.34, 0.48, 0.58, 0.60, 0.14],
                [0.83, 0.54, 0.21, 0.54, 0.81, 0.91],
                [0.74, 0.68, 0.46, 1.03, 0.86, 0.45],
                [0.96, 0.84, 0.30, 0.68, 0.70, 1.05],
            ]
            for (i, f) in folds.enumerated() {
                var path = Path()
                path.move(to: point(0, f[0]))
                path.addCurve(to: point(1, f[1]), control1: point(f[2], f[3]), control2: point(f[4], f[5]))
                var land = path
                land.addLine(to: point(1, 1))
                land.addLine(to: point(0, 1))
                land.closeSubpath()
                let edge = Color(rgb: glow[i % 3])
                let base = Color(rgb: peaks[i])
                context.fill(
                    land,
                    with: .linearGradient(
                        Gradient(colors: [
                            edge.opacity(0.88), base, base.opacity(0.69), edge.opacity(0.78),
                        ]), startPoint: point(0, f[0] - 0.1), endPoint: point(1, f[1] + 0.11)))
                ridgeLight(path, edge, i.isMultiple(of: 2) ? 11 : 19)
                halo(i.isMultiple(of: 2) ? 0.18 : 0.91, f[1], 0.42, peaks[i], 0.8)
            }
            halo(0.19, 0.72, 0.39, glow[1], 0.66)
            halo(0.76, 0.85, 0.33, peaks[5], 0.85)
        }
    }
}
