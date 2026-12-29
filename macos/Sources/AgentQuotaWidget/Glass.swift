import QuotaCore
import SwiftUI

// One live blur per window. Nested surfaces borrow its colors instead of blurring again.
private struct Backdrop: NSViewRepresentable {
    let radius: CGFloat
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = .hudWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerCurve = .continuous
        view.layer?.cornerRadius = radius
        view.layer?.masksToBounds = true
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

private struct OpticsKey: EnvironmentKey {
    static let defaultValue = LiquidGlassStyle.clear.recommended
}

extension EnvironmentValues {
    fileprivate var optics: GlassTuning {
        get { self[OpticsKey.self] }
        set { self[OpticsKey.self] = newValue }
    }
}

private enum Surface {
    case shell, pane, badge, today
}

private struct LiquidGlassSurface: ViewModifier {
    @Environment(\.optics) private var optics
    let radius: CGFloat
    var surface: Surface = .pane
    var tint: Color = .clear
    var lift = 0.5
    private var shell: Bool { surface == .shell }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }
    private var transmission: Double { optics.transparency / 100 }
    private var reflection: Double { optics.specular / 100 }

    // Separate the grazing reflection from the sharper corner glints on wide cards.
    private var fresnel: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .white.opacity(0.54), location: 0),
                .init(color: .white.opacity(0.68), location: 0.065),
                .init(color: Color(rgb: 0xE0D5FF).opacity(0.36), location: 0.24),
                .init(color: .white.opacity(0.075), location: 0.48),
                .init(color: Color(rgb: 0xB8E1FF).opacity(0.26), location: 0.71),
                .init(color: .white.opacity(0.53), location: 0.94),
                .init(color: .white.opacity(0.35), location: 1),
            ], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private func glint(_ corner: UnitPoint, width: CGFloat) -> some View {
        shape.strokeBorder(
            RadialGradient(
                colors: [.white, .clear], center: corner,
                startRadius: radius * 0.68, endRadius: radius * 3.1),
            lineWidth: width)
    }

    @ViewBuilder private var film: some View {
        switch surface {
        case .shell:
            Backdrop(radius: radius)
            // Tint the live blur in panel coordinates so that the light pools follow
            // both the short live card and the taller calendar in preview.
            // Reserve more transmission for the luminous side. A denser right edge
            // keeps bright windows from washing the midnight blue out to grey.
            let light = transmission * transmission
            LinearGradient(
                colors: [
                    Color(rgb: 0x211B4B).opacity(1 - 0.44 * light),
                    Color(rgb: 0x151E4B).opacity(1 - 0.27 * light),
                    Color(rgb: 0x101331).opacity(1 - 0.13 * light),
                ], startPoint: .topLeading, endPoint: .bottomTrailing)
            EllipticalGradient(
                colors: [Color(rgb: 0x422782).opacity(0.52), .clear],
                center: UnitPoint(x: 0, y: 0.21), endRadiusFraction: 0.7)
            EllipticalGradient(
                colors: [Color(rgb: 0x174184).opacity(0.46), .clear],
                center: UnitPoint(x: 0.98, y: 0.15), endRadiusFraction: 0.6)
            EllipticalGradient(
                colors: [Color(rgb: 0x126B82).opacity(0.64), .clear],
                center: UnitPoint(x: 0.03, y: 0.81), endRadiusFraction: 0.52)
            Color(rgb: 0x060923).opacity(0.39 * (1 - transmission))
        case .pane:
            Color(rgb: 0x090B30).opacity(0.50 - 0.18 * transmission)
            RadialGradient(
                colors: [tint.opacity(0.115), .clear],
                center: UnitPoint(x: 0.085, y: 0.5), startRadius: 0, endRadius: 67)
        case .badge:
            Color(rgb: 0x080D2C).opacity(0.52)
            RadialGradient(
                colors: [tint.opacity(0.64), tint.opacity(0.13), .clear],
                center: UnitPoint(x: 0.54, y: 1.13), startRadius: 0, endRadius: radius * 2.25)
        case .today:
            Color(rgb: 0x143D71).opacity(0.64)
            RadialGradient(
                colors: [Color(rgb: 0x6AE5FF).opacity(0.52), .clear],
                center: UnitPoint(x: 0.5, y: 1.12), startRadius: 0, endRadius: 23)
        }
    }

    func body(content: Content) -> some View {
        let width: CGFloat = shell || surface == .today ? 1 : 0.75
        content.background {
            ZStack(alignment: .top) {
                film
                // Fixed size in points: this never grows into the text when a panel gets taller.
                LinearGradient(colors: [.white.opacity(0.16), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: shell ? 5 : 3)
                    .opacity(reflection * lift)
            }
            .clipShape(shape).allowsHitTesting(false)
        }
        .overlay {
            ZStack {
                // A hairline separates neighboring panes even with all glints turned off.
                shape.strokeBorder(
                    Color(rgb: 0x9ABCE4).opacity(surface == .today ? 0.58 : 0.11),
                    lineWidth: width)
                ZStack {
                    shape.strokeBorder(fresnel, lineWidth: width)
                    shape.inset(by: width).strokeBorder(
                        LinearGradient(
                            colors: [
                                Color(rgb: 0xD3BFFF).opacity(0.65), .clear, .clear,
                                Color(rgb: 0x92E4FF).opacity(0.52),
                            ], startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 0.5)
                }.opacity(reflection * lift)
                ZStack {
                    glint(.topLeading, width: width)
                    glint(.bottomTrailing, width: width).opacity(0.8)
                }.opacity(reflection * lift)
            }.allowsHitTesting(false)
        }
    }
}

extension View {
    func glass(_ radius: CGFloat, tint: Color = .clear, lift: Double = 0.5) -> some View {
        modifier(LiquidGlassSurface(radius: radius, tint: tint, lift: lift))
    }

    func calendarGlass(today: Bool) -> some View {
        modifier(LiquidGlassSurface(radius: 10.5, surface: today ? .today : .pane, lift: today ? 1 : 0.42))
    }

    func shell(_ optics: GlassTuning) -> some View {
        modifier(LiquidGlassSurface(radius: 23, surface: .shell, lift: 1))
            .environment(\.optics, optics)
            .environment(\.colorScheme, .dark)
            .foregroundStyle(Color.white)
    }

    func crisp() -> some View {
        shadow(color: .black.opacity(0.46), radius: 0.85, y: 0.5)
    }
}

struct GlassDivider: View {
    var body: some View {
        LinearGradient(
            colors: [.clear, Color(rgb: 0xBDDEFF).opacity(0.38), Color(rgb: 0xA3D3FF).opacity(0.24), .clear],
            startPoint: .leading, endPoint: .trailing
        )
        .frame(height: 0.5)
    }
}

struct GlassAction: ButtonStyle {
    var tint: Color = .clear
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 11.5, weight: .medium)).crisp()
            .padding(.horizontal, 12).frame(height: 29)
            .background(tint.opacity(configuration.isPressed ? 0.62 : 0.32), in: Capsule())
            .glass(15, tint: tint, lift: configuration.isPressed ? 1 : 0.74)
            .contentShape(Capsule())
            .opacity(enabled ? 1 : 0.46)
    }
}

struct GlassSelector<Value: Hashable>: View {
    let values: [Value]
    @Binding var selection: Value
    var spokenTitle: ((Value) -> String)? = nil
    let title: (Value) -> String

    var body: some View {
        HStack(spacing: 1) {
            ForEach(values, id: \.self) { value in
                Button {
                    selection = value
                } label: {
                    Text(title(value)).lineLimit(1).minimumScaleFactor(0.95).font(
                        .system(size: 11.5, weight: .medium)
                    ).crisp()
                        .frame(maxWidth: .infinity).frame(height: 26).contentShape(Capsule())
                        .background {
                            if selection == value {
                                Capsule().fill(Color(rgb: 0x619DDC).opacity(0.34)).glass(13, lift: 0.95)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(spokenTitle?(value) ?? title(value))
                .accessibilityAddTraits(selection == value ? .isSelected : [])
            }
        }.padding(3).background(.black.opacity(0.18), in: Capsule()).glass(16, lift: 0.34)
    }
}

struct Mark: View {
    let service: Service
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 24, y: size.height / 24)
            let ink = service.tint
            if service == .codex {
                context.translateBy(x: 12, y: 12)
                // Six identical interlocking arms, one radial seam per arm.
                for _ in 0..<6 {
                    var arm = Path()
                    arm.move(to: CGPoint(x: -3.35, y: 1.934))
                    arm.addLine(to: CGPoint(x: -3.35, y: -6.16))
                    arm.addLine(to: CGPoint(x: 0.7, y: -8.5))
                    arm.addCurve(
                        to: CGPoint(x: 9.43, y: -2.16),
                        control1: CGPoint(x: 5.12, y: -11.05), control2: CGPoint(x: 10.5, y: -7.1))
                    context.stroke(
                        arm, with: .color(ink),
                        style: StrokeStyle(lineWidth: 1.44, lineCap: .round, lineJoin: .round))
                    context.rotate(by: .degrees(60))
                }
            } else if service == .antigravity {
                var arch = Path()
                arch.move(to: CGPoint(x: 0.8, y: 20.2))
                arch.addCurve(
                    to: CGPoint(x: 7.1, y: 6.3), control1: CGPoint(x: 4.3, y: 15.5),
                    control2: CGPoint(x: 5.8, y: 9.7))
                arch.addQuadCurve(to: CGPoint(x: 10.2, y: 4.2), control: CGPoint(x: 7.8, y: 4.2))
                arch.addLine(to: CGPoint(x: 13.8, y: 4.2))
                arch.addQuadCurve(to: CGPoint(x: 16.9, y: 6.3), control: CGPoint(x: 16.2, y: 4.2))
                arch.addCurve(
                    to: CGPoint(x: 23.2, y: 20.2), control1: CGPoint(x: 18.2, y: 9.7),
                    control2: CGPoint(x: 19.7, y: 15.5))
                arch.addCurve(
                    to: CGPoint(x: 12, y: 12.4), control1: CGPoint(x: 18.5, y: 20.2),
                    control2: CGPoint(x: 16.2, y: 12.4))
                arch.addCurve(
                    to: CGPoint(x: 0.8, y: 20.2), control1: CGPoint(x: 7.8, y: 12.4),
                    control2: CGPoint(x: 5.5, y: 20.2))
                context.fill(arch, with: .color(ink))
            } else if service == .claude {
                context.translateBy(x: 12, y: 12)
                for i in 0..<14 {
                    var ray = Path()
                    ray.move(to: CGPoint(x: 0, y: 2))
                    ray.addLine(to: CGPoint(x: i % 3 == 0 ? 0.9 : 0, y: i % 2 == 0 ? 10 : 8))
                    context.stroke(
                        ray, with: .color(ink), style: StrokeStyle(lineWidth: 2.3, lineCap: .round))
                    context.rotate(by: .degrees(360 / 14))
                }
            } else if service == .gemini {
                var star = Path()
                star.move(to: CGPoint(x: 12, y: 1))
                for end in [
                    CGPoint(x: 23, y: 12), CGPoint(x: 12, y: 23), CGPoint(x: 1, y: 12), CGPoint(x: 12, y: 1),
                ] {
                    star.addQuadCurve(to: end, control: CGPoint(x: 12, y: 12))
                }
                context.fill(star, with: .color(ink))
            } else if service == .copilot {
                for x in [2.0, 13] {
                    let lens = Path(roundedRect: CGRect(x: x, y: 5, width: 9, height: 8), cornerRadius: 3)
                    context.stroke(lens, with: .color(ink), lineWidth: 2)
                }
                var chin = Path()
                chin.move(to: CGPoint(x: 2, y: 14))
                chin.addQuadCurve(to: CGPoint(x: 22, y: 14), control: CGPoint(x: 12, y: 27))
                context.stroke(chin, with: .color(ink), lineWidth: 2)
            } else if service == .cursor {
                var arrow = Path()
                arrow.addLines([
                    .init(x: 3, y: 3), .init(x: 21, y: 11), .init(x: 14, y: 13), .init(x: 12, y: 21),
                    .init(x: 3, y: 3),
                ])
                context.stroke(arrow, with: .color(ink), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                context.stroke(
                    Path {
                        $0.move(to: .init(x: 4, y: 4))
                        $0.addLine(to: .init(x: 14, y: 13))
                    }, with: .color(ink), lineWidth: 2)
            } else {
                let box = Path(roundedRect: CGRect(x: 3, y: 2, width: 18, height: 20), cornerRadius: 3)
                context.stroke(box, with: .color(ink), lineWidth: 2.5)
                context.fill(Path(CGRect(x: 8, y: 10, width: 8, height: 7)), with: .color(ink))
            }
        }
    }
}

struct Badge: View {
    let service: Service
    var size: CGFloat = 36
    var body: some View {
        Mark(service: service)
            .frame(width: size * 0.62, height: size * 0.62)
            .crisp()
            .frame(width: size, height: size)
            .modifier(LiquidGlassSurface(radius: size * 0.37, surface: .badge, tint: service.tint, lift: 1))
            .shadow(color: .black.opacity(0.14), radius: 3, y: 2)
            .accessibilityHidden(true)
    }
}

struct Signal: View {
    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach([6, 12, 17, 10, 4], id: \.self) { h in
                Capsule().frame(width: 2.5, height: CGFloat(h))
            }
        }.foregroundStyle(
            LinearGradient(
                colors: [Service.codex.tint, Service.antigravity.tint], startPoint: .leading,
                endPoint: .trailing))
    }
}
