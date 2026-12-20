import HelmKit
import SwiftUI
import UIKit

struct KeyboardSheet: View {
    @ObservedObject var session: SessionController
    @Binding var latched: KeyModifiers
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @FocusState private var typing: Bool

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        ZStack {
            HelmBackdrop()
                .ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    typeCard
                    keysSection
                    shortcutsSection
                    footnote
                }
                .padding(.horizontal, 20)
                .padding(.top, 22)
                .padding(.bottom, 30)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Type on \(session.host.name)")
                    .font(.system(size: 23, weight: .heavy, design: .rounded))
                    .foregroundStyle(HelmTheme.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Text("Text goes straight to the active app on your Mac.")
                    .font(.system(size: 12.5, weight: .regular, design: .rounded))
                    .foregroundStyle(HelmTheme.textSecondary)
            }
            Spacer()
            Button("Done") { dismiss() }
                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                .foregroundStyle(HelmTheme.amber)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Capsule().fill(HelmTheme.amber.opacity(0.14)))
                .overlay(Capsule().strokeBorder(HelmTheme.amber.opacity(0.26), lineWidth: 1))
                .buttonStyle(.plain)
        }
    }

    private var typeCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("SEND TEXT")
                .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                .tracking(1.5)
                .foregroundStyle(HelmTheme.textTertiary)
            HStack(spacing: 9) {
                TextField("", text: $text, prompt: Text("Type a message, URL or command…").foregroundStyle(HelmTheme.textTertiary), axis: .vertical)
                    .lineLimit(1...3)
                    .focused($typing)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .font(.system(size: 16, weight: .medium, design: .rounded))
                    .foregroundStyle(HelmTheme.textPrimary)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(HelmTheme.strokeStrong, lineWidth: 1))
                    .onSubmit { sendText() }
                Button {
                    sendText()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 16, weight: .heavy))
                        .foregroundStyle(Color(hex: 0x1F1709))
                        .frame(width: 46, height: 46)
                        .background(
                            LinearGradient(colors: [Color(hex: 0xFFD58F), HelmTheme.amber], startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                        .opacity(text.isEmpty ? 0.45 : 1)
                }
                .buttonStyle(.plain)
                .disabled(text.isEmpty)
                .accessibilityLabel("Send text")
            }
        }
    }

    private var keysSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("KEYS")
                    .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                    .tracking(1.5)
                    .foregroundStyle(HelmTheme.textTertiary)
                Spacer()
                if !latched.isEmpty {
                    Button {
                        latched = []
                    } label: {
                        Text("\(modifierText(latched)) latched · clear")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .foregroundStyle(HelmTheme.amber)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(HelmTheme.amber.opacity(0.13)))
                    }
                    .buttonStyle(.plain)
                }
            }
            LazyVGrid(columns: columns, spacing: 8) {
                specialKey("Esc", code: MacKey.escape.rawValue)
                specialKey("Tab", code: MacKey.tab.rawValue)
                specialKey("⌫ Delete", code: MacKey.delete.rawValue)
                specialKey("↵ Return", code: MacKey.returnKey.rawValue)
                specialKey("Space", code: MacKey.space.rawValue)
                specialKey("⌦ Fwd del", code: MacKey.forwardDelete.rawValue)
                specialKey("←", code: MacKey.leftArrow.rawValue)
                specialKey("↑", code: MacKey.upArrow.rawValue)
                specialKey("↓", code: MacKey.downArrow.rawValue)
                specialKey("→", code: MacKey.rightArrow.rawValue)
                specialKey("Home", code: MacKey.home.rawValue)
                specialKey("End", code: MacKey.end.rawValue)
            }
        }
    }

    private var shortcutsSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("SHORTCUTS")
                .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                .tracking(1.5)
                .foregroundStyle(HelmTheme.textTertiary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                shortcut("Copy", glyph: "⌘C", code: MacKey.keyC.rawValue, modifiers: [.command])
                shortcut("Paste", glyph: "⌘V", code: MacKey.keyV.rawValue, modifiers: [.command])
                shortcut("Cut", glyph: "⌘X", code: MacKey.keyX.rawValue, modifiers: [.command])
                shortcut("Undo", glyph: "⌘Z", code: MacKey.keyZ.rawValue, modifiers: [.command])
                shortcut("Redo", glyph: "⇧⌘Z", code: MacKey.keyZ.rawValue, modifiers: [.command, .shift])
                shortcut("Select all", glyph: "⌘A", code: MacKey.keyA.rawValue, modifiers: [.command])
                shortcut("Save", glyph: "⌘S", code: MacKey.keyS.rawValue, modifiers: [.command])
                shortcut("Close window", glyph: "⌘W", code: MacKey.keyW.rawValue, modifiers: [.command])
                shortcut("Switch app", glyph: "⌘⇥", code: MacKey.tab.rawValue, modifiers: [.command])
                shortcut("Spotlight", glyph: "⌘Space", code: MacKey.space.rawValue, modifiers: [.command])
                shortcut("Hide app", glyph: "⌘H", code: 4, modifiers: [.command])
                shortcut("Quit app", glyph: "⌘Q", code: MacKey.keyQ.rawValue, modifiers: [.command])
            }
        }
    }

    private var footnote: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(HelmTheme.mint)
                .padding(.top, 1)
            Text("Turn on Accessibility for Helm Host on your Mac to let keys and clicks through. Text is sent as Unicode, so emoji and accents work too.")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(HelmTheme.textTertiary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func specialKey(_ label: String, code: UInt16) -> some View {
        Button {
            tap(code: code, extra: [])
        } label: {
            Text(label)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(HelmTheme.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color.white.opacity(0.065)))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(HelmTheme.stroke, lineWidth: 1))
        }
        .buttonStyle(KeyPressStyle())
    }

    private func shortcut(_ title: String, glyph: String, code: UInt16, modifiers: KeyModifiers) -> some View {
        Button {
            tap(code: code, extra: modifiers)
        } label: {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(HelmTheme.textPrimary)
                Spacer(minLength: 4)
                Text(glyph)
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(HelmTheme.amberSoft)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color.white.opacity(0.065)))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(HelmTheme.stroke, lineWidth: 1))
        }
        .buttonStyle(KeyPressStyle())
    }

    private func modifierText(_ modifiers: KeyModifiers) -> String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text
    }

    private func tap(code: UInt16, extra: KeyModifiers) {
        let modifiers = latched.union(extra)
        session.send(.key(code: code, modifiers: modifiers))
        if !latched.isEmpty { latched = [] }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func sendText() {
        guard !text.isEmpty else { return }
        session.send(.text(text))
        text = ""
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

private struct KeyPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
