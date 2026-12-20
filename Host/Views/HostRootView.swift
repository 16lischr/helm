import HelmKit
import SwiftUI

struct HostRootView: View {
    @EnvironmentObject private var model: HostModel
    @State private var showAddressPicker = false

    var body: some View {
        ZStack {
            HelmBackdrop()
            HStack(alignment: .top, spacing: 28) {
                sidebar
                    .frame(width: 326)
                dashboard
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .padding(.top, 42)
            .padding(.horizontal, 30)
            .padding(.bottom, 24)
        }
        .frame(minWidth: 1080, minHeight: 760)
        .preferredColorScheme(.dark)
        .onAppear { model.start() }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 13) {
                HelmMark(size: 46)
                VStack(alignment: .leading, spacing: 3) {
                    Text("HELM")
                        .font(.system(size: 21, weight: .heavy, design: .rounded))
                        .tracking(5)
                        .foregroundStyle(HelmTheme.textPrimary)
                    HStack(spacing: 6) {
                        Text("HOST")
                            .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                            .tracking(2)
                            .foregroundStyle(HelmTheme.ink)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(HelmTheme.amber))
                        Text("v0.1.0 · macOS")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(HelmTheme.textTertiary)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 0) {
                (Text("Your Mac is\nat the ")
                    + Text("helm.").foregroundStyle(HelmTheme.amber))
                    .font(.system(size: 43, weight: .heavy, design: .rounded))
                    .foregroundStyle(HelmTheme.textPrimary)
                    .lineSpacing(-6)
                    .fixedSize(horizontal: false, vertical: true)
                Text("A private remote desktop you actually own. Open source, encrypted end to end, no account in sight.")
                    .font(.system(size: 14, weight: .regular, design: .rounded))
                    .foregroundStyle(HelmTheme.textSecondary)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 14)
            }
            .padding(.top, 28)

            statusCard
                .padding(.top, 24)

            if model.isDemo {
                demoCard
                    .padding(.top, 14)
            } else {
                permissionsCard
                    .padding(.top, 14)
            }

            qualityRow
                .padding(.top, 16)

            Spacer(minLength: 12)

            HStack(spacing: 8) {
                Text("MIT licensed")
                Text("·")
                Text("No account")
                Text("·")
                Text("No cloud")
            }
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(HelmTheme.textTertiary)
        }
    }

    private var statusCard: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(statusColor.opacity(0.18)).frame(width: 34, height: 34)
                Circle().fill(statusColor).frame(width: 10, height: 10)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(statusTitle)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(HelmTheme.textPrimary)
                Text("Port \(String(model.port)) · \(model.defaultQuality.title) · \(model.isDemo ? "Demo feed" : "Live display")")
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(HelmTheme.textSecondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "sailboat.fill")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(HelmTheme.amber.opacity(0.85))
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 13)
        .glassCard(cornerRadius: 18, strong: true)
    }

    private var statusColor: Color {
        if model.lastError != nil { return HelmTheme.coral }
        if !model.isListening { return HelmTheme.amber }
        return model.pairingOpen ? HelmTheme.mint : HelmTheme.amber
    }

    private var statusTitle: String {
        if model.lastError != nil { return "Harbour blocked" }
        if !model.isListening { return "Opening the harbour…" }
        return model.pairingOpen ? "Ready for boarding" : "Pairing paused"
    }

    private var demoCard: some View {
        HStack(alignment: .top, spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(HelmTheme.amber.opacity(0.15))
                    .frame(width: 30, height: 30)
                Image(systemName: "sparkles")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(HelmTheme.amber)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("Demo feed · no permissions")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(HelmTheme.textPrimary)
                Text("A synthetic desktop is streamed through the real H.264 pipeline so you can try Helm on any Mac.")
                    .font(.system(size: 11.5, weight: .regular, design: .rounded))
                    .foregroundStyle(HelmTheme.textSecondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .glassCard(cornerRadius: 18)
    }

    private var permissionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("PERMISSIONS")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .tracking(1.8)
                    .foregroundStyle(HelmTheme.textTertiary)
                Spacer()
                Button {
                    model.refreshPermissions()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(HelmIconButtonStyle())
                .help("Check permissions again")
            }
            PermissionRow(
                icon: "rectangle.dashed.badge.record",
                title: "Screen Recording",
                detail: "Streams this Mac's display",
                granted: model.screenPermissionGranted,
                action: { model.requestScreenRecording() }
            )
            PermissionRow(
                icon: "cursorarrow.click.2",
                title: "Accessibility",
                detail: "Lets taps and keys reach apps",
                granted: model.accessibilityGranted,
                action: { model.requestAccessibility() }
            )
        }
        .padding(15)
        .glassCard(cornerRadius: 18)
    }

    private var qualityRow: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("New sessions")
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(HelmTheme.textPrimary)
                Text(model.defaultQuality.detail)
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(HelmTheme.textTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Menu {
                ForEach(VideoQuality.allCases) { quality in
                    Button {
                        model.defaultQuality = quality
                    } label: {
                        if quality == model.defaultQuality {
                            Label(quality.title, systemImage: "checkmark")
                        } else {
                            Text(quality.title)
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(model.defaultQuality.title)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 8, weight: .bold))
                }
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(HelmTheme.textPrimary)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(Capsule().fill(Color.white.opacity(0.07)))
                .overlay(Capsule().strokeBorder(HelmTheme.stroke, lineWidth: 1))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 2)
    }

    // MARK: - Dashboard

    private var dashboard: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                dashboardHeader
                if let error = model.lastError {
                    banner(text: error, icon: "exclamationmark.triangle.fill", tint: HelmTheme.coral)
                } else if let notice = model.lastNotice {
                    banner(text: notice, icon: "bell.fill", tint: HelmTheme.mint)
                }
                pairingCard
                activeSessionsSection
                pairedDevicesSection
                awayFromHomeTip
            }
            .padding(.bottom, 6)
        }
    }

    private var dashboardHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Pair a device")
                    .font(.system(size: 27, weight: .heavy, design: .rounded))
                    .foregroundStyle(HelmTheme.textPrimary)
                Text("Open Helm on iPhone or iPad, scan, and take the wheel.")
                    .font(.system(size: 13, weight: .regular, design: .rounded))
                    .foregroundStyle(HelmTheme.textSecondary)
            }
            Spacer()
            HStack(spacing: 9) {
                Text("Allow new pairings")
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(HelmTheme.textSecondary)
                Toggle("Allow new pairings", isOn: $model.pairingOpen)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(HelmTheme.mint)
            }
            .padding(.leading, 14)
            .padding(.trailing, 9)
            .padding(.vertical, 7)
            .background(Capsule().fill(Color.white.opacity(0.055)))
            .overlay(Capsule().strokeBorder(HelmTheme.stroke, lineWidth: 1))
        }
    }

    private func banner(text: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(tint)
            Text(text)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(HelmTheme.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Button {
                model.lastNotice = nil
                model.lastError = nil
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(HelmIconButtonStyle())
            .scaleEffect(0.8)
        }
        .padding(.leading, 13)
        .padding(.trailing, 7)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(tint.opacity(0.11)))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(tint.opacity(0.22), lineWidth: 1))
    }

    private var pairingCard: some View {
        HStack(alignment: .center, spacing: 26) {
            qrTile
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("PAIRING CODE")
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .tracking(1.8)
                        .foregroundStyle(HelmTheme.textTertiary)
                    Spacer()
                    Button {
                        model.regenerateCode()
                    } label: {
                        Label("New code", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(HelmPillButtonStyle())
                    .help("Rotate the pairing code. Paired devices stay paired.")
                }

                codeCapsules
                    .padding(.top, 9)

                HStack(spacing: 9) {
                    addressMenu
                    Button {
                        model.copyPairingLink()
                    } label: {
                        Label("Copy link", systemImage: "link")
                    }
                    .buttonStyle(HelmPillButtonStyle())
                }
                .padding(.top, 14)

                HStack(spacing: 7) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(HelmTheme.mint)
                    Text("One scan pairs this device. Every frame is sealed with ChaCha20-Poly1305.")
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(HelmTheme.textSecondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 13)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(20)
        .glassCard(cornerRadius: 28, strong: true)
    }

    private var qrTile: some View {
        VStack(spacing: 9) {
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(HelmTheme.paper)
                QRCodeView(text: model.pairingLink, side: 188)
                    .padding(18)
                    .blur(radius: model.canPair ? 0 : 7)
                    .opacity(model.canPair ? 1 : 0.35)

                if !model.canPair {
                    VStack(spacing: 8) {
                        if model.isListening {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 22, weight: .bold))
                                .foregroundStyle(HelmTheme.amber)
                            Text("Pairing paused")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                            Text("Flip the switch to reopen")
                                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                .foregroundStyle(.white.opacity(0.65))
                        } else {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                            Text("Opening port…")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                        }
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(hex: 0x071824).opacity(0.88)))
                }
            }
            .frame(width: 224, height: 224)
            .overlay(alignment: .topLeading) {
                if model.isDemo {
                    Text("DEMO FEED")
                        .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                        .tracking(1.2)
                        .foregroundStyle(HelmTheme.ink)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(HelmTheme.amber))
                        .offset(x: -5, y: -8)
                }
            }

            Text(model.canPair ? "Scan with Helm on iPhone or iPad" : (model.isListening ? "Pairing is paused" : "Listening for a free port…"))
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(HelmTheme.textSecondary)
        }
        .frame(width: 232)
    }

    private var codeGroups: [String] {
        model.formattedPairingCode.split(separator: "-").map(String.init)
    }

    private var codeCapsules: some View {
        HStack(spacing: 7) {
            ForEach(Array(codeGroups.enumerated()), id: \.offset) { _, group in
                Text(model.canPair ? group : "••••")
                    .font(.system(size: 21, weight: .heavy, design: .monospaced))
                    .tracking(1.5)
                    .foregroundStyle(HelmTheme.amberSoft)
                    .frame(width: 79, height: 45)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(hex: 0x071824).opacity(0.7)))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(HelmTheme.amber.opacity(0.3), lineWidth: 1))
            }
        }
        .opacity(model.canPair ? 1 : 0.55)
    }

    private var addressMenu: some View {
        Button {
            showAddressPicker.toggle()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "network")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(HelmTheme.mint)
                VStack(alignment: .leading, spacing: 1) {
                    Text("ADDRESS · \(model.selectedAddressLabel)")
                        .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                        .tracking(1.2)
                        .foregroundStyle(HelmTheme.textTertiary)
                    Text("\(model.selectedAddress):\(String(model.port))")
                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(HelmTheme.textPrimary)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(HelmTheme.textTertiary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(HelmTheme.stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
        .popover(isPresented: $showAddressPicker, arrowEdge: .bottom) {
            addressPicker
        }
    }

    private var addressPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("CONNECT VIA")
                .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                .tracking(1.6)
                .foregroundStyle(HelmTheme.textTertiary)
            ForEach(model.addresses) { address in
                Button {
                    model.selectedAddress = address.address
                    showAddressPicker = false
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: address.address == "127.0.0.1" ? "laptopcomputer" : (address.address.hasPrefix("100.") ? "globe.americas.fill" : "wifi"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(HelmTheme.mint)
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(address.address == "127.0.0.1" ? "This Mac" : (address.address.hasPrefix("100.") ? "Tailscale" : address.interface.uppercased()))
                                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                .foregroundStyle(HelmTheme.textPrimary)
                            Text("\(address.address):\(String(model.port))")
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(HelmTheme.textSecondary)
                        }
                        Spacer(minLength: 8)
                        if address.address == model.selectedAddress {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(HelmTheme.amber)
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(address.address == model.selectedAddress ? Color.white.opacity(0.08) : Color.clear)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            Text("Use a Tailscale 100.x address when you're away from home. The QR code follows your pick.")
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .foregroundStyle(HelmTheme.textTertiary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
        .padding(13)
        .frame(width: 286, alignment: .leading)
        .background(Color(hex: 0x0B2232))
        .preferredColorScheme(.dark)
    }

    // MARK: - Sessions and devices

    private var activeSessionsSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionHeader(title: "At the helm", trailing: model.sessions.isEmpty ? "No active sessions" : "\(model.sessions.count) live")
            if model.sessions.isEmpty {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(Color.white.opacity(0.05))
                            .frame(width: 44, height: 44)
                        Image(systemName: "rectangle.inset.filled.and.person.filled")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(HelmTheme.textTertiary)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("No one has the wheel yet")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundStyle(HelmTheme.textPrimary)
                        Text("Connect from Helm and this card turns into a live session monitor.")
                            .font(.system(size: 12, weight: .regular, design: .rounded))
                            .foregroundStyle(HelmTheme.textSecondary)
                    }
                    Spacer()
                }
                .padding(13)
                .glassCard(cornerRadius: 18)
            } else {
                ForEach(model.sessions) { session in
                    ActiveSessionCard(session: session) {
                        model.endSession(id: session.id)
                    }
                }
            }
        }
    }

    private var pairedDevicesSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionHeader(
                title: "Paired devices",
                trailing: model.clients.isEmpty ? "None yet" : "\(model.clients.count) trusted"
            )
            if model.clients.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "person.crop.circle.badge.plus")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(HelmTheme.amber)
                    Text("No devices paired yet — scan the code above to bring your first device aboard.")
                        .font(.system(size: 12.5, weight: .medium, design: .rounded))
                        .foregroundStyle(HelmTheme.textSecondary)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 13)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
                        .foregroundStyle(HelmTheme.strokeStrong)
                )
            } else {
                VStack(spacing: 7) {
                    ForEach(model.clients.prefix(4)) { client in
                        pairedDeviceRow(client)
                    }
                }
            }
        }
    }

    private func pairedDeviceRow(_ client: PairedClient) -> some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(HelmTheme.mint.opacity(0.12))
                    .frame(width: 34, height: 34)
                Image(systemName: deviceSymbol(for: client.name))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(HelmTheme.mint)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(client.name)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(HelmTheme.textPrimary)
                Text("Paired \(client.pairedAt.formatted(date: .abbreviated, time: .shortened)) · Ed25519 pinned")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(HelmTheme.textTertiary)
            }
            Spacer()
            Button {
                model.revoke(client)
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(HelmIconButtonStyle(tint: HelmTheme.textTertiary))
            .help("Revoke \(client.name)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.06), lineWidth: 1))
    }

    private func deviceSymbol(for name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("ipad") { return "ipad" }
        if lower.contains("mac") { return "laptopcomputer" }
        if lower.contains("watch") { return "applewatch" }
        return "iphone"
    }

    private var awayFromHomeTip: some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                Circle().fill(HelmTheme.amber.opacity(0.14)).frame(width: 28, height: 28)
                Image(systemName: "globe.americas.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(HelmTheme.amber)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Away from home?")
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .foregroundStyle(HelmTheme.textPrimary)
                Text("Put this Mac and your device on the same Tailscale tailnet, then choose its 100.x address in the menu above. Helm never routes through a third-party relay.")
                    .font(.system(size: 11.5, weight: .regular, design: .rounded))
                    .foregroundStyle(HelmTheme.textSecondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 2)
        .padding(.top, 2)
    }

    private func sectionHeader(title: String, trailing: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 16, weight: .heavy, design: .rounded))
                .foregroundStyle(HelmTheme.textPrimary)
            Spacer()
            Text(trailing.uppercased())
                .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                .tracking(1.5)
                .foregroundStyle(HelmTheme.textTertiary)
        }
        .padding(.horizontal, 2)
    }
}

// MARK: - Components

private struct PermissionRow: View {
    let icon: String
    let title: String
    let detail: String
    let granted: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill((granted ? HelmTheme.mint : HelmTheme.amber).opacity(0.15))
                    .frame(width: 31, height: 31)
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(granted ? HelmTheme.mint : HelmTheme.amber)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(HelmTheme.textPrimary)
                Text(detail)
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(HelmTheme.textTertiary)
            }
            Spacer(minLength: 4)
            if granted {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                    Text("On")
                }
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .foregroundStyle(HelmTheme.mint)
            } else {
                Button("Grant", action: action)
                    .buttonStyle(HelmPillButtonStyle(prominent: true, tint: HelmTheme.amber))
            }
        }
    }
}

private struct ActiveSessionCard: View {
    let session: ActiveSessionSummary
    let onEnd: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(HelmTheme.mint.opacity(0.14))
                    .frame(width: 48, height: 48)
                Image(systemName: "ipad.and.iphone")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(HelmTheme.mint)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(session.clientName)
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                        .foregroundStyle(HelmTheme.textPrimary)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        Circle().fill(HelmTheme.mint).frame(width: 5, height: 5)
                        Text("LIVE")
                    }
                    .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                    .tracking(1)
                    .foregroundStyle(HelmTheme.mint)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(HelmTheme.mint.opacity(0.12)))
                }
                Text(sessionDetail)
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(HelmTheme.textSecondary)
                    .lineLimit(1)
                Text(session.lastActivity.map { "Last input · \($0)" } ?? (session.mode == .trusted ? "Trusted device · encrypted channel" : "Newly paired · encrypted channel"))
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(HelmTheme.textTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            metric(value: String(format: "%.0f", session.stats?.fps ?? 0), label: "FPS")
            metric(value: String(format: "%.1f", session.stats?.megabitsPerSecond ?? 0), label: "MBPS")
            Button(action: onEnd) {
                HStack(spacing: 5) {
                    Image(systemName: "stop.fill").font(.system(size: 8, weight: .bold))
                    Text("End")
                }
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .foregroundStyle(HelmTheme.coral)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(Capsule().fill(HelmTheme.coral.opacity(0.13)))
                .overlay(Capsule().strokeBorder(HelmTheme.coral.opacity(0.28), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("End \(session.clientName)'s session")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .glassCard(cornerRadius: 20, strong: true)
    }

    private var sessionDetail: String {
        let resolution = session.pixelWidth > 0 ? "\(session.pixelWidth)×\(session.pixelHeight)" : "Negotiating display"
        return "\(session.displayName) · \(resolution) · \(session.quality.title)"
    }

    private func metric(value: String, label: String) -> some View {
        VStack(spacing: 1) {
            Text(value)
                .font(.system(size: 15, weight: .heavy, design: .monospaced))
                .foregroundStyle(HelmTheme.textPrimary)
            Text(label)
                .font(.system(size: 8, weight: .heavy, design: .rounded))
                .tracking(1.1)
                .foregroundStyle(HelmTheme.textTertiary)
        }
        .frame(minWidth: 38)
    }
}
