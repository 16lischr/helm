import SwiftUI

enum HelmTheme {
    static let ink = Color(hex: 0x06121C)
    static let inkDeep = Color(hex: 0x040C14)
    static let inkSoft = Color(hex: 0x0B2232)
    static let amber = Color(hex: 0xFFB454)
    static let amberSoft = Color(hex: 0xFFD08A)
    static let mint = Color(hex: 0x63E6D2)
    static let coral = Color(hex: 0xFF8273)
    static let paper = Color(hex: 0xF6F2E9)
    static let textPrimary = Color(hex: 0xF5F2EA)
    static let textSecondary = Color(hex: 0x98AEBE)
    static let textTertiary = Color(hex: 0x6B8193)
    static let card = Color.white.opacity(0.05)
    static let cardStrong = Color.white.opacity(0.075)
    static let stroke = Color.white.opacity(0.10)
    static let strokeStrong = Color.white.opacity(0.16)
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

/// The Helm mark: an eight-spoke ship's wheel on a deep-sea tile.
struct HelmMark: View {
    var size: CGFloat = 44

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: 0x129C93), Color(hex: 0x0A4259), Color(hex: 0x071E31)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.38), .white.opacity(0.04)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
            Canvas { context, canvasSize in
                let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
                let rim = min(canvasSize.width, canvasSize.height) * 0.27
                let hub = rim * 0.34
                let handle = rim * 0.22
                let gold = Color(hex: 0xFFD08A)

                for index in 0..<8 {
                    let angle = Double(index) * .pi / 4
                    let direction = CGPoint(x: cos(angle), y: sin(angle))
                    var spoke = Path()
                    spoke.move(to: CGPoint(x: center.x + direction.x * hub, y: center.y + direction.y * hub))
                    spoke.addLine(to: CGPoint(x: center.x + direction.x * (rim + handle * 1.4), y: center.y + direction.y * (rim + handle * 1.4)))
                    context.stroke(spoke, with: .color(gold), style: StrokeStyle(lineWidth: size * 0.045, lineCap: .round))

                    let gripRadius = rim + handle * 1.9
                    let grip = CGPoint(x: center.x + direction.x * gripRadius, y: center.y + direction.y * gripRadius)
                    let dot = CGRect(x: grip.x - handle * 0.54, y: grip.y - handle * 0.54, width: handle * 1.08, height: handle * 1.08)
                    context.fill(Path(ellipseIn: dot), with: .color(gold))
                }

                let rimRect = CGRect(x: center.x - rim, y: center.y - rim, width: rim * 2, height: rim * 2)
                context.stroke(Path(ellipseIn: rimRect), with: .color(gold), lineWidth: size * 0.075)

                let hubRect = CGRect(x: center.x - hub, y: center.y - hub, width: hub * 2, height: hub * 2)
                context.fill(Path(ellipseIn: hubRect), with: .color(HelmTheme.amber))
                let hole = hub * 0.38
                let holeRect = CGRect(x: center.x - hole, y: center.y - hole, width: hole * 2, height: hole * 2)
                context.fill(Path(ellipseIn: holeRect), with: .color(Color(hex: 0x0B4257)))
            }
        }
        .frame(width: size, height: size)
        .shadow(color: HelmTheme.amber.opacity(0.25), radius: size * 0.28, x: 0, y: size * 0.12)
    }
}

struct HelmBackdrop: View {
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                LinearGradient(
                    colors: [HelmTheme.ink, Color(hex: 0x0A2231), Color(hex: 0x07151F)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Circle()
                    .fill(HelmTheme.amber.opacity(0.19))
                    .frame(width: 520, height: 520)
                    .blur(radius: 120)
                    .offset(x: proxy.size.width * 0.30, y: -proxy.size.height * 0.36)
                Circle()
                    .fill(HelmTheme.mint.opacity(0.13))
                    .frame(width: 580, height: 580)
                    .blur(radius: 140)
                    .offset(x: -proxy.size.width * 0.36, y: proxy.size.height * 0.38)
                Canvas { context, size in
                    for line in 0..<8 {
                        var path = Path()
                        let baseY = size.height * 0.63 + CGFloat(line) * 36
                        let phase = Double(line) * 0.85
                        path.move(to: CGPoint(x: 0, y: baseY))
                        for x in stride(from: 0, through: size.width, by: 14) {
                            let y = baseY + sin(Double(x) * 0.0105 + phase) * 17
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                        let opacity = line == 0 ? 0.075 : max(0.012, 0.035 - Double(line) * 0.004)
                        context.stroke(path, with: .color(.white.opacity(opacity)), lineWidth: 1)
                    }
                }
            }
        }
        .ignoresSafeArea()
    }
}

struct GlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 24
    var strong: Bool = false

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(strong ? HelmTheme.cardStrong : HelmTheme.card)
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [.white.opacity(0.055), .clear],
                                    startPoint: .topLeading,
                                    endPoint: .center
                                )
                            )
                    }
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.20), .white.opacity(0.05)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat = 24, strong: Bool = false) -> some View {
        modifier(GlassCardModifier(cornerRadius: cornerRadius, strong: strong))
    }
}

struct HelmPillButtonStyle: ButtonStyle {
    var prominent: Bool = false
    var tint: Color = HelmTheme.amber

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
            .foregroundStyle(prominent ? Color(hex: 0x21170A) : HelmTheme.textPrimary)
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .background {
                Capsule(style: .continuous)
                    .fill(prominent ? AnyShapeStyle(tint) : AnyShapeStyle(Color.white.opacity(0.07)))
            }
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(prominent ? Color.white.opacity(0.18) : HelmTheme.strokeStrong, lineWidth: 1)
            }
            .opacity(configuration.isPressed ? 0.72 : 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct HelmIconButtonStyle: ButtonStyle {
    var tint: Color = HelmTheme.textSecondary

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(tint)
            .frame(width: 30, height: 30)
            .background(Circle().fill(Color.white.opacity(configuration.isPressed ? 0.12 : 0.06)))
            .overlay(Circle().strokeBorder(HelmTheme.stroke, lineWidth: 1))
            .contentShape(Circle())
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}
