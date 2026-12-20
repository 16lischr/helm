import HelmKit
import SwiftUI
import UIKit

struct SessionView: View {
    @ObservedObject var session: SessionController
    @EnvironmentObject private var model: ClientModel

    @State private var latched: KeyModifiers = []
    @State private var showKeys = false
    @State private var showHint = true
    @State private var interfaceHidden = ProcessInfo.processInfo.arguments.contains("-hideInterface")

    private var isConnected: Bool {
        session.phase == .connected
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VideoLayerView(sink: session.videoSink)
                .ignoresSafeArea()

            if isConnected {
                remoteLayer
            }

            phaseOverlay
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(interfaceHidden)
        .persistentSystemOverlays(.hidden)
        .task(id: session.phase) {
            guard isConnected else { return }
            showHint = true
            try? await Task.sleep(for: .seconds(7))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.35)) {
                showHint = false
            }
        }
        .sheet(isPresented: $showKeys) {
            KeyboardSheet(session: session, latched: $latched)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Color(hex: 0x07131F))
        }
    }

    // MARK: - Remote surface and controls

    private var remoteLayer: some View {
        ZStack {
            RemoteCanvasView(
                onClick: { button, count in
                    session.send(.click(button: button, count: count, modifiers: latched))
                    clearLatched()
                },
                onPointerMove: { dx, dy in
                    session.send(.pointerMove(dx: Double(dx), dy: Double(dy), modifiers: latched))
                },
                onMouseDown: { button in
                    session.send(.mouseDown(button: button, modifiers: latched))
                },
                onMouseUp: { button in
                    session.send(.mouseUp(button: button, modifiers: latched))
                    clearLatched()
                },
                onScroll: { dx, dy in
                    session.send(.scroll(dx: Double(dx), dy: Double(dy), modifiers: latched))
                }
            )
            .ignoresSafeArea()

            if interfaceHidden {
                showControlsButton
                    .transition(.opacity)
            } else {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(0.64), .black.opacity(0.20), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 150)
                        .allowsHitTesting(false)
                    Spacer(minLength: 0)
                    LinearGradient(colors: [.clear, .black.opacity(0.36), .black.opacity(0.76)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 190)
                        .allowsHitTesting(false)
                }
                .ignoresSafeArea()
                .transition(.opacity)

                VStack(spacing: 0) {
                    topBar
                    Spacer(minLength: 0)
                    bottomArea
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: interfaceHidden)
    }

    /// Small floating affordance shown while the stream is in immersive mode.
    private var showControlsButton: some View {
        VStack {
            HStack {
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.22)) {
                        interfaceHidden = false
                    }
                } label: {
                    Image(systemName: "eye.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white.opacity(0.94))
                        .frame(width: 38, height: 38)
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1))
                        .shadow(color: .black.opacity(0.35), radius: 8, x: 0, y: 2)
                }
                .buttonStyle(ScaleButtonStyle())
                .opacity(0.82)
                .accessibilityLabel("Show controls")
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    private var statusLine: String {
        let title = session.quality.title
        if let stats = session.stats, stats.fps > 0 {
            return String(format: "%.0f fps · %.1f Mbps · %@", stats.fps, stats.megabitsPerSecond, title)
        }
        return "Connected · encrypted · \(title)"
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button {
                model.closeSession(session)
            } label: {
                GlassRoundLabel(icon: "chevron.left")
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityLabel("Disconnect")

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(HelmTheme.mint)
                        .frame(width: 6, height: 6)
                    Text(session.host.name)
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Text(statusLine)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.66))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .shadow(color: .black.opacity(0.55), radius: 4, x: 0, y: 1)

            Spacer(minLength: 4)

            Button {
                withAnimation(.easeInOut(duration: 0.22)) {
                    interfaceHidden = true
                }
            } label: {
                GlassRoundLabel(icon: "eye.slash")
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityLabel("Hide interface")

            Button {
                showKeys = true
            } label: {
                GlassRoundLabel(icon: "keyboard")
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityLabel("Keyboard and keys")

            Menu {
                Section("Stream quality") {
                    ForEach(VideoQuality.allCases) { quality in
                        Button {
                            session.quality = quality
                        } label: {
                            Label(quality.title, systemImage: session.quality == quality ? "checkmark.circle.fill" : "circle")
                        }
                    }
                }
                Divider()
                Button {
                    session.send(.click(button: .right, count: 1, modifiers: latched))
                    clearLatched()
                } label: {
                    Label("Right-click", systemImage: "cursorarrow.click.2")
                }
                Button {
                    withAnimation(.easeInOut(duration: 0.22)) {
                        interfaceHidden = true
                    }
                } label: {
                    Label("Hide interface", systemImage: "eye.slash")
                }
                Divider()
                Button(role: .destructive) {
                    model.closeSession(session)
                } label: {
                    Label("Disconnect", systemImage: "xmark.circle")
                }
            } label: {
                GlassRoundLabel(icon: "ellipsis")
            }
            .accessibilityLabel("Session options")
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 12)
        .background(Color.black.opacity(0.001))
    }

    private var bottomArea: some View {
        VStack(spacing: 9) {
            if let notice = session.notice {
                HStack(alignment: .top, spacing: 7) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(HelmTheme.amber)
                        .padding(.top, 1)
                    Text(notice)
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.black.opacity(0.62)))
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(HelmTheme.amber.opacity(0.28), lineWidth: 1))
            }

            if showHint && session.notice == nil {
                Text("Drag to move pointer · Tap to click · Hold to grab\nTwo-finger tap: right-click · Two-finger drag: scroll")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.90))
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .lineLimit(2)
                    .minimumScaleFactor(0.72)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.13), lineWidth: 1))
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            keyBar
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
        .background(Color.black.opacity(0.001))
    }

    private var keyBar: some View {
        HStack(spacing: 5) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    modifierCap(.control, "⌃")
                    modifierCap(.option, "⌥")
                    modifierCap(.shift, "⇧")
                    modifierCap(.command, "⌘")
                    Rectangle()
                        .fill(.white.opacity(0.15))
                        .frame(width: 1, height: 22)
                        .padding(.horizontal, 1)
                    keyCap("esc") { tapKey(MacKey.escape.rawValue) }
                    keyCap("tab") { tapKey(MacKey.tab.rawValue) }
                    keyCap("⌫") { tapKey(MacKey.delete.rawValue) }
                    keyCap("↵") { tapKey(MacKey.returnKey.rawValue) }
                    keyCap("←") { tapKey(MacKey.leftArrow.rawValue) }
                    keyCap("↑") { tapKey(MacKey.upArrow.rawValue) }
                    keyCap("↓") { tapKey(MacKey.downArrow.rawValue) }
                    keyCap("→") { tapKey(MacKey.rightArrow.rawValue) }
                }
                .padding(.horizontal, 1)
            }

            Rectangle()
                .fill(.white.opacity(0.15))
                .frame(width: 1, height: 22)

            Button {
                showKeys = true
            } label: {
                Image(systemName: "keyboard")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color(hex: 0x1F1709))
                    .frame(width: 38, height: 36)
                    .background(
                        LinearGradient(colors: [Color(hex: 0xFFD58F), HelmTheme.amber], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                    )
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityLabel("Open keyboard")
        }
        .padding(5)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.15), lineWidth: 1))
    }

    private func modifierCap(_ modifier: KeyModifiers, _ label: String) -> some View {
        let active = latched.contains(modifier)
        return Button {
            if active {
                latched.remove(modifier)
            } else {
                latched.insert(modifier)
            }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } label: {
            Text(label)
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(active ? Color(hex: 0x1F1709) : Color.white)
                .frame(width: 38, height: 38)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(active ? HelmTheme.amber : Color.white.opacity(0.10))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(active ? Color.white.opacity(0.35) : Color.white.opacity(0.10), lineWidth: 1)
                )
                .shadow(color: active ? HelmTheme.amber.opacity(0.45) : .clear, radius: 8)
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityLabel(modifierName(modifier))
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func keyCap(_ label: String, action: @escaping () -> Void) -> some View {
        let isWide = label.count > 1
        return Button(action: action) {
            Text(label)
                .font(.system(size: isWide ? 12 : 15, weight: .bold, design: .rounded))
                .foregroundStyle(.white.opacity(0.92))
                .frame(minWidth: isWide ? 38 : 34, minHeight: 38)
                .padding(.horizontal, isWide ? 5 : 0)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(.white.opacity(0.09), lineWidth: 1))
        }
        .buttonStyle(ScaleButtonStyle())
    }

    private func tapKey(_ code: UInt16) {
        session.send(.key(code: code, modifiers: latched))
        clearLatched()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func clearLatched() {
        if !latched.isEmpty {
            latched = []
        }
    }

    private func modifierName(_ modifier: KeyModifiers) -> String {
        switch modifier {
        case .command: "Command"
        case .control: "Control"
        case .option: "Option"
        case .shift: "Shift"
        default: "Modifier"
        }
    }

    // MARK: - Phase overlays

    @ViewBuilder
    private var phaseOverlay: some View {
        switch session.phase {
        case .connected:
            EmptyView()
        case .connecting:
            connectingOverlay
        case .failed(let message):
            failureOverlay(
                icon: "wifi.exclamationmark",
                tint: HelmTheme.coral,
                title: "Couldn't connect",
                message: message,
                primaryTitle: "Try again",
                primaryAction: retry,
                secondaryTitle: "Pair again",
                secondaryAction: { model.pairAgain(for: session) },
                tertiaryTitle: "Close",
                tertiaryAction: { model.closeSession(session) }
            )
        case .ended(let reason):
            failureOverlay(
                icon: "moon.stars.fill",
                tint: HelmTheme.amber,
                title: "Session ended",
                message: reason,
                primaryTitle: "Reconnect",
                primaryAction: retry,
                secondaryTitle: nil,
                secondaryAction: nil,
                tertiaryTitle: "Done",
                tertiaryAction: { model.closeSession(session) }
            )
        }
    }

    private func retry() {
        latched = []
        session.retry()
    }

    private var connectingOverlay: some View {
        ZStack {
            HelmBackdrop()
                .ignoresSafeArea()
            VStack(spacing: 16) {
                HelmMark(size: 76)
                Text("Tying up at\n\(session.host.name)")
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .foregroundStyle(HelmTheme.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(-2)
                    .padding(.top, 4)
                HStack(spacing: 7) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(HelmTheme.amber)
                    Text("End-to-end encrypted · \(session.host.endpoint)")
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(HelmTheme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Button("Cancel") {
                    model.closeSession(session)
                }
                .buttonStyle(HelmGlassButtonStyle(height: 46))
                .padding(.top, 10)
            }
            .padding(.horizontal, 28)
        }
    }

    private func failureOverlay(
        icon: String,
        tint: Color,
        title: String,
        message: String,
        primaryTitle: String,
        primaryAction: @escaping () -> Void,
        secondaryTitle: String?,
        secondaryAction: (() -> Void)?,
        tertiaryTitle: String,
        tertiaryAction: @escaping () -> Void
    ) -> some View {
        ZStack {
            HelmBackdrop()
                .ignoresSafeArea()
            VStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(tint.opacity(0.14))
                        .frame(width: 84, height: 84)
                    Circle()
                        .strokeBorder(tint.opacity(0.28), lineWidth: 1)
                        .frame(width: 84, height: 84)
                    Image(systemName: icon)
                        .font(.system(size: 32, weight: .medium))
                        .foregroundStyle(tint)
                }
                Text(title)
                    .font(.system(size: 27, weight: .heavy, design: .rounded))
                    .foregroundStyle(HelmTheme.textPrimary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
                Text(message)
                    .font(.system(size: 14.5, weight: .regular, design: .rounded))
                    .foregroundStyle(HelmTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 10) {
                    Button(primaryTitle, action: primaryAction)
                        .buttonStyle(HelmPrimaryButtonStyle(height: 52))
                    if let secondaryTitle, let secondaryAction {
                        Button(secondaryTitle, action: secondaryAction)
                            .buttonStyle(HelmGlassButtonStyle(fullWidth: true, height: 50))
                    }
                    Button(tertiaryTitle, action: tertiaryAction)
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                        .foregroundStyle(HelmTheme.textSecondary)
                        .padding(.vertical, 10)
                        .buttonStyle(.plain)
                }
                .padding(.top, 8)
            }
            .frame(maxWidth: 340)
            .padding(.horizontal, 24)
        }
    }
}

// MARK: - Shared small controls

struct GlassRoundLabel: View {
    let icon: String

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 40, height: 40)
            .background(.ultraThinMaterial, in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.16), lineWidth: 1))
            .contentShape(Circle())
    }
}

struct ScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
