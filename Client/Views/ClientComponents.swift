import SwiftUI

struct HelmPrimaryButtonStyle: ButtonStyle {
    var tint: Color = HelmTheme.amber
    var height: CGFloat = 54

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .bold, design: .rounded))
            .foregroundStyle(Color(hex: 0x1F1709))
            .frame(maxWidth: .infinity, minHeight: height)
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: 0xFFD58F), tint, Color(hex: 0xF09B3B)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(.white.opacity(0.35), lineWidth: 1)
                    }
                    .shadow(color: tint.opacity(configuration.isPressed ? 0.15 : 0.32), radius: configuration.isPressed ? 8 : 18, x: 0, y: configuration.isPressed ? 4 : 10)
            }
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

struct HelmGlassButtonStyle: ButtonStyle {
    var fullWidth: Bool = false
    var height: CGFloat = 54

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15.5, weight: .bold, design: .rounded))
            .foregroundStyle(HelmTheme.textPrimary)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: height)
            .padding(.horizontal, fullWidth ? 0 : 18)
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.12 : 0.07))
                    .overlay {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(HelmTheme.strokeStrong, lineWidth: 1)
                    }
            }
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

struct ClientCardModifier: ViewModifier {
    var radius: CGFloat = 24
    var strong: Bool = false

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(strong ? Color.white.opacity(0.075) : Color.white.opacity(0.05))
                    .overlay {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [.white.opacity(0.06), .clear],
                                    startPoint: .topLeading,
                                    endPoint: .center
                                )
                            )
                    }
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.22), .white.opacity(0.05)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
    }
}

extension View {
    func clientCard(radius: CGFloat = 24, strong: Bool = false) -> some View {
        modifier(ClientCardModifier(radius: radius, strong: strong))
    }
}

struct HostGlyph: View {
    let name: String
    var size: CGFloat = 52
    var accent: Color = HelmTheme.mint

    private var symbol: String {
        let lower = name.lowercased()
        if lower.contains("ipad") { return "ipad" }
        if lower.contains("mini") || lower.contains("studio") { return "macmini" }
        return "laptopcomputer"
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [accent.opacity(0.36), Color(hex: 0x0A2233), Color(hex: 0x081521)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
                .strokeBorder(.white.opacity(0.22), lineWidth: 1)
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .medium))
                .foregroundStyle(Color(hex: 0xF8F5EE))
        }
        .frame(width: size, height: size)
        .shadow(color: accent.opacity(0.25), radius: 12, x: 0, y: 7)
    }
}

/// Compact at-a-glance remote desktop illustration used on the home screen.
struct HelmPreviewCard: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: 0x0A1B2A), Color(hex: 0x0E2E3E), Color(hex: 0x0A2231)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Canvas { context, size in
                for line in 0..<4 {
                    var path = Path()
                    let baseY = size.height * 0.62 + CGFloat(line) * 20
                    path.move(to: CGPoint(x: 0, y: baseY))
                    for x in stride(from: 0, through: size.width, by: 10) {
                        let y = baseY + sin(Double(x) * 0.035 + Double(line)) * 6
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                    context.stroke(path, with: .color(.white.opacity(0.08 - Double(line) * 0.015)), lineWidth: 1)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))

            Circle()
                .fill(HelmTheme.amber.opacity(0.30))
                .frame(width: 150, height: 150)
                .blur(radius: 42)
                .offset(x: 112, y: -48)

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Circle().fill(HelmTheme.mint).frame(width: 6, height: 6)
                    Text("LIVE SESSION")
                        .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                        .tracking(1.6)
                        .foregroundStyle(HelmTheme.mint)
                    Spacer()
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(HelmTheme.textTertiary)
                    Text("H.264")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(HelmTheme.textTertiary)
                }
                Spacer()
                HStack(alignment: .center, spacing: 14) {
                    HelmMark(size: 50)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Your Mac, on your terms.")
                            .font(.system(size: 17, weight: .heavy, design: .rounded))
                            .foregroundStyle(HelmTheme.textPrimary)
                        Text("Tap, type and scroll as if you were there.")
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .foregroundStyle(HelmTheme.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                Spacer()
                HStack(spacing: 6) {
                    metricPill(icon: "speedometer", text: "30 fps")
                    metricPill(icon: "waveform.path.ecg", text: "6 Mbps")
                    metricPill(icon: "checkmark.shield.fill", text: "Sealed")
                }
            }
            .padding(17)
        }
        .frame(height: 182)
        .overlay {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.25), .white.opacity(0.05)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1
                )
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func metricPill(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .bold))
            Text(text)
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
        }
        .foregroundStyle(HelmTheme.textPrimary.opacity(0.9))
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Capsule().fill(Color.white.opacity(0.08)))
        .overlay(Capsule().strokeBorder(.white.opacity(0.08), lineWidth: 1))
    }
}

struct FeatureStrip: View {
    var body: some View {
        HStack(spacing: 0) {
            feature(icon: "lock.shield.fill", title: "Encrypted", detail: "End to end", tint: HelmTheme.mint)
            divider
            feature(icon: "curlybraces", title: "Open source", detail: "MIT licensed", tint: HelmTheme.amber)
            divider
            feature(icon: "network", title: "Anywhere", detail: "LAN · Tailscale", tint: Color(hex: 0x8FB8FF))
        }
        .padding(.vertical, 13)
        .clientCard(radius: 20)
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.08))
            .frame(width: 1, height: 28)
    }

    private func feature(icon: String, title: String, detail: String, tint: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(HelmTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(detail)
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .foregroundStyle(HelmTheme.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 5)
        .frame(maxWidth: .infinity)
    }
}
