import AppKit
import SwiftUI

@main
struct HelmHostApp: App {
    @NSApplicationDelegateAdaptor(HostAppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

/// Owns the main window and menu bar item directly so Helm Host opens
/// reliably whether launched from Finder, Xcode, or the command line.
@MainActor
final class HostAppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var model: HostModel?
    private var window: NSWindow?
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setbuf(stdout, nil)
        setbuf(stderr, nil)

        let model = HostModel()
        self.model = model

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1160, height: 800),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Helm Host"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(calibratedRed: 0.024, green: 0.071, blue: 0.110, alpha: 1)
        window.isOpaque = true
        window.minSize = NSSize(width: 1080, height: 760)
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("HelmHostMainWindow")
        window.contentView = NSHostingView(rootView: HostRootView().environmentObject(model))
        window.center()
        window.makeKeyAndOrderFront(nil)
        self.window = window

        installMainMenu()
        installStatusItem()
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        model.start()

        if let snapshotPath = Self.argument("-snapshot") {
            let delay = Self.argument("-snapshotDelay").flatMap(Double.init) ?? 2.2
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.saveSnapshot(to: snapshotPath)
                NSApp.terminate(nil)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showMainWindow() }
        return true
    }

    // MARK: - Main menu

    private func installMainMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Helm Host", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Show Helm Host", action: #selector(showMainWindow), keyEquivalent: "0").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Helm Host", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit Helm Host", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        NSApp.mainMenu = mainMenu
    }

    // MARK: - Menu bar item

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "sailboat.fill", accessibilityDescription: "Helm Host") ?? NSImage(systemSymbolName: "sailboat", accessibilityDescription: "Helm Host")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "Helm Host"
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let model else { return }
        let status = NSMenuItem(title: model.isListening ? "Helm Host · listening on \(model.port)" : "Helm Host · opening port…", action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        if !model.sessions.isEmpty {
            let count = model.sessions.count == 1 ? "1 device at the helm" : "\(model.sessions.count) devices at the helm"
            let item = NSMenuItem(title: count, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(menuItem("Show Helm Host", action: #selector(showMainWindow)))
        menu.addItem(menuItem("Copy Pairing Link", action: #selector(copyPairingLink)))
        menu.addItem(menuItem(model.pairingOpen ? "Pause Pairing" : "Resume Pairing", action: #selector(togglePairing)))
        if !model.sessions.isEmpty {
            menu.addItem(.separator())
            for session in model.sessions {
                menu.addItem(menuItem("End \(session.clientName)'s session", action: #selector(endSession(_:)), represented: session.id.uuidString))
            }
        }
        menu.addItem(.separator())
        menu.addItem(menuItem("Quit Helm Host", action: #selector(quit), key: "q"))
    }

    private func menuItem(_ title: String, action: Selector, key: String = "", represented: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.representedObject = represented
        return item
    }

    @objc private func showMainWindow() {
        if window == nil { return }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func copyPairingLink() {
        model?.copyPairingLink()
    }

    @objc private func togglePairing() {
        model?.pairingOpen.toggle()
    }

    @objc private func endSession(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let id = UUID(uuidString: raw) else { return }
        model?.endSession(id: id)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - Developer snapshots

    /// Saves a PNG of the host window without needing Screen Recording permission.
    /// Enabled with `-snapshot <path>` (used for README screenshots).
    private func saveSnapshot(to path: String) {
        guard let contentView = window?.contentView,
              let representation = contentView.bitmapImageRepForCachingDisplay(in: contentView.bounds) else {
            hostDebugLog("snapshot: could not allocate bitmap")
            return
        }
        contentView.cacheDisplay(in: contentView.bounds, to: representation)
        guard let data = representation.representation(using: .png, properties: [:]) else {
            hostDebugLog("snapshot: could not encode PNG")
            return
        }
        do {
            try data.write(to: URL(fileURLWithPath: path))
            hostDebugLog("snapshot: wrote \(path)")
        } catch {
            hostDebugLog("snapshot: write failed \(error)")
        }
    }

    private static func argument(_ flag: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }
}
