import SwiftUI
import UIKit

struct HomeView: View {
    @EnvironmentObject private var model: ClientModel
    @Environment(\.horizontalSizeClass) private var horizontalSize

    private var isRegular: Bool { horizontalSize == .regular }

    var body: some View {
        ZStack {
            HelmBackdrop()
                .ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    if model.hosts.isEmpty {
                        emptyContent
                    } else {
                        connectedContent
                    }
                    FeatureStrip()
                        .padding(.top, 20)
                    footer
                        .padding(.top, 16)
                }
                .frame(maxWidth: 1000, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 26)
            }
        }
        .preferredColorScheme(.dark)
        .sheet(item: $model.pairingRequest) { request in
            PairingSheet(request: request)
                .environmentObject(model)
                .preferredColorScheme(.dark)
        }
        .fullScreenCover(item: $model.activeSession) { session in
            SessionView(session: session)
                .environmentObject(model)
                .preferredColorScheme(.dark)
        }
        .onOpenURL { url in
            model.handleIncomingURL(url)
        }
        .alert("Helm", isPresented: Binding(
            get: { model.lastError != nil },
            set: { if !$0 { model.lastError = nil } }
        )) {
            Button("OK", role: .cancel) { model.lastError = nil }
        } message: {
            Text(model.lastError ?? "")
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 10) {
            HelmMark(size: 36)
            Text("HELM")
                .font(.system(size: 18, weight: .heavy, design: .rounded))
                .tracking(4.5)
                .foregroundStyle(HelmTheme.textPrimary)
            Spacer()
            HStack(spacing: 5) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 8.5, weight: .bold))
                Text("E2E ENCRYPTED")
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                    .tracking(1.2)
            }
            .foregroundStyle(HelmTheme.mint)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(HelmTheme.mint.opacity(0.11)))
            .overlay(Capsule().strokeBorder(HelmTheme.mint.opacity(0.24), lineWidth: 1))
        }
        .padding(.bottom, 22)
    }

    // MARK: - Empty state

    private var emptyContent: some View {
        Group {
            if isRegular {
                HStack(alignment: .top, spacing: 38) {
                    VStack(alignment: .leading, spacing: 22) {
                        heroText(fontSize: 62)
                        actionButtons
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(spacing: 16) {
                        HelmPreviewCard()
                        stepsCard
                    }
                    .frame(maxWidth: 420)
                }
            } else {
                VStack(alignment: .leading, spacing: 18) {
                    heroText(fontSize: 44)
                    HelmPreviewCard()
                    actionButtons
                    stepsCard
                }
            }
        }
    }

    private func heroText(fontSize: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("OPEN-SOURCE REMOTE DESKTOP")
                .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                .tracking(2)
                .foregroundStyle(HelmTheme.amber)
            (Text("Your Mac.\nIn your ")
                + Text("pocket.").foregroundStyle(HelmTheme.amber))
                .font(.system(size: fontSize, weight: .heavy, design: .rounded))
                .foregroundStyle(HelmTheme.textPrimary)
                .lineSpacing(-5)
                .fixedSize(horizontal: false, vertical: true)
            Text("Take the helm of your Mac from iPhone or iPad. Low-latency H.264, real taps and typing, sealed end to end — and completely free.")
                .font(.system(size: isRegular ? 16 : 14.5, weight: .regular, design: .rounded))
                .foregroundStyle(HelmTheme.textSecondary)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var actionButtons: some View {
        VStack(spacing: 10) {
            Button {
                model.beginPairing(scan: true)
            } label: {
                Label("Scan pairing QR", systemImage: "qrcode.viewfinder")
            }
            .buttonStyle(HelmPrimaryButtonStyle())

            Button {
                model.beginPairing(scan: false)
            } label: {
                Label("Enter address & code", systemImage: "keyboard")
            }
            .buttonStyle(HelmGlassButtonStyle(fullWidth: true))
        }
    }

    private var stepsCard: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 7) {
                Image(systemName: "map.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(HelmTheme.amber)
                Text("THREE STEPS ABOARD")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .tracking(1.7)
                    .foregroundStyle(HelmTheme.textTertiary)
            }
            step(number: "1", title: "Open Helm Host on your Mac", detail: "It shows a QR code and a 12-character pairing code.")
            step(number: "2", title: "Pair this device once", detail: "Scan the code, or type the address and code by hand.")
            step(number: "3", title: "Take the wheel", detail: "Tap to click, drag to select, two-finger scroll, type with the keyboard.")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .clientCard(radius: 22)
    }

    private func step(number: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Text(number)
                .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                .foregroundStyle(Color(hex: 0x1F1709))
                .frame(width: 24, height: 24)
                .background(Circle().fill(HelmTheme.amber))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundStyle(HelmTheme.textPrimary)
                Text(detail)
                    .font(.system(size: 11.5, weight: .regular, design: .rounded))
                    .foregroundStyle(HelmTheme.textSecondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Connected home

    private var connectedContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 9) {
                Text("OPEN-SOURCE REMOTE DESKTOP")
                    .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                    .tracking(2)
                    .foregroundStyle(HelmTheme.amber)
                Text("Welcome back, Captain.")
                    .font(.system(size: isRegular ? 48 : 34, weight: .heavy, design: .rounded))
                    .foregroundStyle(HelmTheme.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Text("Pick a Mac and drop straight into a private, encrypted session.")
                    .font(.system(size: isRegular ? 16 : 14, weight: .regular, design: .rounded))
                    .foregroundStyle(HelmTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, 22)

            HStack(alignment: .firstTextBaseline) {
                Text("Your Macs")
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .foregroundStyle(HelmTheme.textPrimary)
                Spacer()
                Text(model.hosts.count == 1 ? "1 PAIRED" : "\(model.hosts.count) PAIRED")
                    .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                    .tracking(1.5)
                    .foregroundStyle(HelmTheme.textTertiary)
            }
            .padding(.horizontal, 2)
            .padding(.bottom, 10)

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: isRegular ? 290 : 300), spacing: 12)],
                spacing: 12
            ) {
                ForEach(Array(model.hosts.enumerated()), id: \.element.id) { index, host in
                    HostCard(
                        host: host,
                        accent: index.isMultiple(of: 2) ? HelmTheme.mint : HelmTheme.amber,
                        onConnect: { model.connect(to: host) },
                        onForget: { model.forget(host) }
                    )
                }
                AddMacCard {
                    model.beginPairing(scan: true)
                }
            }
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 6) {
            Image(systemName: "heart.fill")
                .font(.system(size: 9))
                .foregroundStyle(HelmTheme.amber)
            Text("Free forever · MIT licensed · No account, no ads, no telemetry")
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .foregroundStyle(HelmTheme.textTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Host card

private struct HelmCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

struct HostCard: View {
    let host: SavedHost
    let accent: Color
    let onConnect: () -> Void
    let onForget: () -> Void

    var body: some View {
        Button(action: onConnect) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 13) {
                    HostGlyph(name: host.name, size: 50, accent: accent)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(host.name)
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundStyle(HelmTheme.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Text(host.endpoint)
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(HelmTheme.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 4)
                    ZStack {
                        Circle()
                            .fill(HelmTheme.amber.opacity(0.16))
                            .frame(width: 36, height: 36)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 13, weight: .heavy))
                            .foregroundStyle(HelmTheme.amber)
                    }
                }
                HStack(spacing: 6) {
                    Circle()
                        .fill(HelmTheme.mint)
                        .frame(width: 6, height: 6)
                    Text("Paired · tap to connect")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(HelmTheme.textSecondary)
                    Spacer(minLength: 4)
                    Text(lastUsed)
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(HelmTheme.textTertiary)
                        .lineLimit(1)
                }
            }
            .padding(15)
            .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
            .clientCard(radius: 24, strong: true)
        }
        .buttonStyle(HelmCardButtonStyle())
        .contextMenu {
            Button {
                UIPasteboard.general.string = host.endpoint
            } label: {
                Label("Copy address", systemImage: "doc.on.doc")
            }
            Button(role: .destructive, action: onForget) {
                Label("Forget this Mac", systemImage: "trash")
            }
        }
        .accessibilityLabel("Connect to \(host.name)")
    }

    private var lastUsed: String {
        guard let date = host.lastConnectedAt else { return "Not connected yet" }
        let seconds = max(0, Date().timeIntervalSince(date))
        if seconds < 90 { return "Just now" }
        if seconds < 3_600 { return "\(Int(seconds / 60)) min ago" }
        if seconds < 86_400 { return "\(Int(seconds / 3_600)) h ago" }
        return "\(Int(seconds / 86_400)) d ago"
    }
}

struct AddMacCard: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 13) {
                ZStack {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                        .foregroundStyle(HelmTheme.strokeStrong)
                        .frame(width: 50, height: 50)
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(HelmTheme.amber)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Add another Mac")
                        .font(.system(size: 15.5, weight: .bold, design: .rounded))
                        .foregroundStyle(HelmTheme.textPrimary)
                    Text("Scan a QR code or enter a code")
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(HelmTheme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(HelmTheme.textTertiary)
            }
            .padding(.horizontal, 15)
            .frame(maxWidth: .infinity, minHeight: 118)
            .background {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [7, 6]))
                    .foregroundStyle(HelmTheme.strokeStrong)
                    .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.white.opacity(0.022)))
            }
        }
        .buttonStyle(HelmCardButtonStyle())
    }
}
