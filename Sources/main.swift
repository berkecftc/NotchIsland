import AppKit
import Combine
import SwiftUI

/// Otomatik başlatma, kullanıcının LaunchAgents klasöründeki tek bir dosyadır.
/// SMAppService, Apple geliştirici imzası olmayan bu uygulamanın kaydını reddediyor.
enum LoginItem {
    private static let label = "local.notchisland"
    private static let file = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/LaunchAgents/\(label).plist")
    private static var executable: String { Bundle.main.executablePath ?? CommandLine.arguments[0] }

    /// Uygulama taşındıysa eski yolu gösteren dosya "açık" sayılmaz.
    static var isEnabled: Bool {
        guard let data = try? Data(contentsOf: file),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return false }
        return (plist["ProgramArguments"] as? [String])?.first == executable
    }

    static func enable() throws {
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [executable],
            "AssociatedBundleIdentifiers": [label],
            "RunAtLoad": true,
            "ProcessType": "Interactive",
        ]
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: file, options: .atomic)
    }

    static func toggle() {
        do {
            if isEnabled { try FileManager.default.removeItem(at: file) } else { try enable() }
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

/// Adaya sağ tıklayınca çıkan menü.
struct IslandMenu: View {
    var body: some View {
        Button("Ayarlar…") { AppDelegate.shared.showSettings() }
        Toggle("Girişte Otomatik Başlat", isOn: Binding(get: { LoginItem.isEnabled }, set: { _ in LoginItem.toggle() }))
        Divider()
        Button("NotchIsland'dan Çık") { NSApp.terminate(nil) }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static let shared = AppDelegate()

    let controller = IslandController()
    private var settingsWindow: NSWindow?
    private var statusItem: NSStatusItem?
    private var subscription: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMainMenu()
        controller.start()
        updateStatusItem()
        subscription = Preferences.shared.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusItem() }
    }

    /// Müzik çalmıyorken ada görünmez; uygulamayı yeniden açmak ayarları getirir.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return false
    }

    @objc func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            window.title = "NotchIsland Ayarları"
            window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            window.setContentSize(CGSize(width: 760, height: 640))
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func updateStatusItem() {
        guard Preferences.shared.menuBarIcon != (statusItem != nil) else { return }
        if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
            return
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "music.note", accessibilityDescription: "NotchIsland")
        let menu = NSMenu()
        menu.addItem(withTitle: "Ayarlar…", action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "NotchIsland'dan Çık", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    /// Görünmez ama ayarlar penceresinde ⌘W ve ⌘Q'nun çalışmasını sağlar.
    private func makeMainMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "Pencereyi Kapat", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        menu.addItem(withTitle: "Çık", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        let root = NSMenu()
        let item = NSMenuItem()
        item.submenu = menu
        root.addItem(item)
        return root
    }
}

// `NotchIsland --enable-login-item`: otomatik başlatmayı arayüz olmadan açar.
if CommandLine.arguments.contains("--enable-login-item") {
    do { try LoginItem.enable() } catch { print("Hata: \(error)") }
    print("Otomatik başlatma:", LoginItem.isEnabled ? "açık" : "kapalı")
    exit(LoginItem.isEnabled ? 0 : 1)
}

MainActor.assumeIsolated { NSApplication.shared.delegate = AppDelegate.shared }
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.run()
