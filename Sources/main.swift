import AppKit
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
        Toggle("Girişte Otomatik Başlat", isOn: Binding(get: { LoginItem.isEnabled }, set: { _ in LoginItem.toggle() }))
        Divider()
        Button("NotchIsland'dan Çık") { NSApp.terminate(nil) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: IslandController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = IslandController()
        controller.start()
        self.controller = controller
    }

    /// Müzik çalmıyorken ada görünmez; uygulamayı yeniden açmak ayarlara ulaşmanın yoludur.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        let alert = NSAlert()
        alert.messageText = "NotchIsland çalışıyor"
        alert.informativeText = "Spotify veya Apple Music çalmaya başladığında çentikte görünür."
        alert.addButton(withTitle: "Tamam")
        alert.addButton(withTitle: LoginItem.isEnabled ? "Girişte Başlatma" : "Girişte Başlat")
        alert.addButton(withTitle: "Çık")
        NSApp.activate()
        switch alert.runModal() {
        case .alertSecondButtonReturn: LoginItem.toggle()
        case .alertThirdButtonReturn: NSApp.terminate(nil)
        default: break
        }
        return false
    }
}

// `NotchIsland --enable-login-item`: otomatik başlatmayı arayüz olmadan açar.
if CommandLine.arguments.contains("--enable-login-item") {
    do { try LoginItem.enable() } catch { print("Hata: \(error)") }
    print("Otomatik başlatma:", LoginItem.isEnabled ? "açık" : "kapalı")
    exit(LoginItem.isEnabled ? 0 : 1)
}

let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.run()
