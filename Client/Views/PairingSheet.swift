import AVFoundation
import HelmKit
import SwiftUI
import UIKit

struct PairingSheet: View {
    enum Mode: String, CaseIterable {
        case scan
        case manual

        var title: String {
            switch self {
            case .scan: "Scan QR"
            case .manual: "Manual"
            }
        }

        var icon: String {
            switch self {
            case .scan: "qrcode.viewfinder"
            case .manual: "keyboard"
            }
        }
    }

    private enum Field: Hashable {
        case host
        case port
        case code
    }

    let request: PairingRequest
    @EnvironmentObject private var model: ClientModel
    @Environment(\.dismiss) private var dismiss

    @State private var mode: Mode
    @State private var host: String
    @State private var port: String
    @State private var code: String
    @State private var macName: String
    @State private var hostKey: String?
    @State private var cameraAvailable: Bool
    @State private var isPairing = false
    @State private var errorMessage: String?
    @FocusState private var focusedField: Field?

    init(request: PairingRequest) {
        self.request = request
        let info = request.info
        let canScan = AVCaptureDevice.default(for: .video) != nil
        _cameraAvailable = State(initialValue: canScan)
        _mode = State(initialValue: (request.startWithScan && info == nil && canScan) ? .scan : .manual)
        _host = State(initialValue: info?.host ?? "")
        _port = State(initialValue: String(info?.port ?? Int(HelmProtocol.defaultPort)))
        _code = State(initialValue: Self.displayCode(info?.code ?? ""))
        _macName = State(initialValue: info?.name ?? "")
        _hostKey = State(initialValue: info?.key)
    }

    var body: some View {
        ZStack {
            HelmBackdrop()
                .ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    modePicker
                    if mode == .scan {
                        scanContent
                    } else {
                        manualContent
                    }
                    if let errorMessage {
                        errorBanner(errorMessage)
                    }
                    if mode == .manual {
                        pairButton
                    }
                    footnote
                }
                .padding(.horizontal, 20)
                .padding(.top, 22)
                .padding(.bottom, 26)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onChange(of: code) { _, newValue in
            let formatted = Self.displayCode(newValue)
            if formatted != code {
                code = formatted
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(request.info == nil ? "Pair your Mac" : "Pair again")
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .foregroundStyle(HelmTheme.textPrimary)
                Text(request.info == nil ? "One scan and you're at the helm." : "Confirm the code on your Mac to re-pin this device.")
                    .font(.system(size: 13.5, weight: .regular, design: .rounded))
                    .foregroundStyle(HelmTheme.textSecondary)
            }
            Spacer()
            Button {
                model.pairingRequest = nil
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(HelmTheme.textSecondary)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color.white.opacity(0.07)))
                    .overlay(Circle().strokeBorder(HelmTheme.stroke, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
    }

    private var modePicker: some View {
        HStack(spacing: 4) {
            ForEach(Mode.allCases, id: \.self) { item in
                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        mode = item
                        errorMessage = nil
                        focusedField = nil
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: item.icon)
                            .font(.system(size: 12, weight: .semibold))
                        Text(item.title)
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(mode == item ? HelmTheme.textPrimary : HelmTheme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background {
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(mode == item ? Color.white.opacity(0.10) : Color.clear)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(Color.white.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(HelmTheme.stroke, lineWidth: 1))
    }

    // MARK: - Scan

    @ViewBuilder
    private var scanContent: some View {
        if cameraAvailable {
            ZStack {
                QRScannerView { value in
                    handleScanned(value)
                }
                .frame(height: 330)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))

                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(Color.black.opacity(0.18))
                    .frame(height: 330)
                    .allowsHitTesting(false)

                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .trim(from: 0.04, to: 0.21)
                    .stroke(HelmTheme.amber, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .frame(width: 210, height: 210)
                    .shadow(color: HelmTheme.amber.opacity(0.6), radius: 12)
                    .allowsHitTesting(false)

                VStack {
                    Spacer()
                    HStack(spacing: 6) {
                        Image(systemName: "qrcode.viewfinder")
                        Text("Point at the QR code in Helm Host")
                    }
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.black.opacity(0.55)))
                    .padding(.bottom, 14)
                }
                .frame(height: 330)
                .allowsHitTesting(false)
            }
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(HelmTheme.strokeStrong, lineWidth: 1))
        } else {
            VStack(spacing: 12) {
                HelmMark(size: 58)
                Text("Camera not available")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(HelmTheme.textPrimary)
                Text("This device can't scan QR codes right now. Switch to Manual and paste your pairing link or type the code.")
                    .font(.system(size: 13, weight: .regular, design: .rounded))
                    .foregroundStyle(HelmTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .padding(.horizontal, 16)
                Button {
                    withAnimation(.easeOut(duration: 0.18)) { mode = .manual }
                } label: {
                    Label("Use manual entry", systemImage: "keyboard")
                }
                .buttonStyle(HelmGlassButtonStyle(height: 46))
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 26)
            .clientCard(radius: 26)
        }
    }

    // MARK: - Manual

    private var manualContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            if request.info != nil {
                pinnedNotice
            }

            if hasClipboardLink {
                Button {
                    pasteLink()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "doc.on.clipboard.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(HelmTheme.amber)
                        Text("Paste pairing link from clipboard")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(HelmTheme.textPrimary)
                        Spacer()
                        Image(systemName: "arrow.down.doc")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(HelmTheme.textTertiary)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 11)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(HelmTheme.amber.opacity(0.10)))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(HelmTheme.amber.opacity(0.24), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            field(title: "MAC ADDRESS OR HOSTNAME", icon: "network") {
                TextField("", text: $host, prompt: Text("192.168.1.13 or my-mac.local").foregroundStyle(HelmTheme.textTertiary))
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.URL)
                    .submitLabel(.next)
                    .focused($focusedField, equals: .host)
                    .onSubmit { focusedField = .port }
                    .font(.system(size: 16, weight: .semibold, design: .monospaced))
                    .foregroundStyle(HelmTheme.textPrimary)
            }

            HStack(alignment: .top, spacing: 12) {
                field(title: "PORT", icon: "number", width: 92) {
                    TextField("", text: $port, prompt: Text("4356").foregroundStyle(HelmTheme.textTertiary))
                        .keyboardType(.numberPad)
                        .focused($focusedField, equals: .port)
                        .font(.system(size: 16, weight: .semibold, design: .monospaced))
                        .foregroundStyle(HelmTheme.textPrimary)
                }
                field(title: "PAIRING CODE", icon: "key.fill") {
                    TextField("", text: $code, prompt: Text("K7QM-92XD-4FHT").foregroundStyle(HelmTheme.textTertiary))
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .code)
                        .font(.system(size: 16, weight: .bold, design: .monospaced))
                        .foregroundStyle(HelmTheme.amberSoft)
                        .submitLabel(.go)
                        .onSubmit { pairAndConnect() }
                }
            }
        }
    }

    private var pinnedNotice: some View {
        HStack(spacing: 9) {
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(HelmTheme.mint)
            VStack(alignment: .leading, spacing: 1) {
                Text(hostKey == nil ? "Address from your link" : "Mac identity pinned from QR")
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .foregroundStyle(HelmTheme.textPrimary)
                Text(hostKey == nil ? "Enter the 12-character code from your Mac." : "Helm will refuse to connect if another machine answers at this address.")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(HelmTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(HelmTheme.mint.opacity(0.09)))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(HelmTheme.mint.opacity(0.2), lineWidth: 1))
    }

    private func field<Content: View>(title: String, icon: String, width: CGFloat? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 9, weight: .bold))
                Text(title)
                    .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                    .tracking(1.4)
            }
            .foregroundStyle(HelmTheme.textTertiary)
            content()
                .padding(.horizontal, 13)
                .frame(minHeight: 50)
                .frame(width: width, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Color.white.opacity(0.06)))
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(HelmTheme.strokeStrong, lineWidth: 1))
        }
        .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
    }

    private var pairButton: some View {
        Button {
            pairAndConnect()
        } label: {
            HStack(spacing: 8) {
                if isPairing {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Color(hex: 0x1F1709))
                    Text("Knocking on the door…")
                } else {
                    Image(systemName: "lock.open.fill")
                    Text("Pair & connect")
                }
            }
        }
        .buttonStyle(HelmPrimaryButtonStyle(height: 56))
        .disabled(isPairing || host.trimmingCharacters(in: .whitespaces).isEmpty || code.isEmpty)
        .opacity(isPairing || host.trimmingCharacters(in: .whitespaces).isEmpty || code.isEmpty ? 0.55 : 1)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(HelmTheme.coral)
                .padding(.top, 1)
            Text(message)
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .foregroundStyle(HelmTheme.textPrimary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(HelmTheme.coral.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(HelmTheme.coral.opacity(0.26), lineWidth: 1))
    }

    private var footnote: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(HelmTheme.mint)
                .padding(.top, 1)
            Text("Your pairing code never leaves this connection in the clear. Helm proves you know it, then pins both devices with a key pair.")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(HelmTheme.textTertiary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 2)
    }

    // MARK: - Actions

    private var hasClipboardLink: Bool {
        guard let text = UIPasteboard.general.string else { return false }
        return PairingInfo(pairingLink: text) != nil
    }

    private func pasteLink() {
        guard let text = UIPasteboard.general.string, let info = PairingInfo(pairingLink: text) else {
            errorMessage = "The clipboard doesn't contain a Helm pairing link."
            return
        }
        apply(info)
    }

    private func apply(_ info: PairingInfo) {
        host = info.host
        port = String(info.port)
        macName = info.name
        hostKey = info.key
        code = Self.displayCode(info.code)
        errorMessage = nil
        mode = .manual
    }

    private func handleScanned(_ value: String) {
        guard let info = PairingInfo(pairingLink: value) else {
            errorMessage = "That QR code isn't a Helm pairing code. Open Helm Host on your Mac and scan the code it shows."
            return
        }
        apply(info)
        pairAndConnect()
    }

    private func pairAndConnect() {
        guard !isPairing else { return }
        errorMessage = nil
        focusedField = nil
        let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPort = port.trimmingCharacters(in: .whitespacesAndNewlines)
        let draft = PairingDraft(
            host: trimmedHost,
            port: Int(trimmedPort) ?? -1,
            code: code,
            name: macName,
            hostKey: hostKey
        )
        isPairing = true
        Task { @MainActor in
            do {
                let saved = try await model.pair(using: draft)
                isPairing = false
                model.pairingRequest = nil
                // Let the sheet finish dismissing before presenting the full-screen session.
                try? await Task.sleep(for: .milliseconds(420))
                model.connect(to: saved)
            } catch {
                isPairing = false
                errorMessage = model.pairingMessage(for: error)
                mode = .manual
            }
        }
    }

    /// Uppercases, strips invalid characters, limits to 12 symbols and groups as XXXX-XXXX-XXXX.
    static func displayCode(_ raw: String) -> String {
        let letters = raw.uppercased().filter { $0.isLetter || $0.isNumber }
        let limited = String(letters.prefix(PairingCode.symbolCount))
        let groups = stride(from: 0, to: limited.count, by: 4).map { offset -> String in
            let start = limited.index(limited.startIndex, offsetBy: offset)
            let end = limited.index(start, offsetBy: min(4, limited.count - offset))
            return String(limited[start..<end])
        }
        return groups.joined(separator: "-")
    }
}
