import AppKit
import SwiftUI

/// Hangi uygulamada ne çaldığını bilen tek yer.
@MainActor
final class NowPlaying: ObservableObject {
    @Published private(set) var player: Player?
    @Published private(set) var state: PlayerState?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var tint: Color = .white

    var isPlaying: Bool { state?.isPlaying ?? false }

    private var states: [Player: PlayerState] = [:]
    private var artworkTask: Task<Void, Never>?

    func start() {
        for player in Player.allCases {
            DistributedNotificationCenter.default().addObserver(
                forName: player.notification, object: nil, queue: .main
            ) { [weak self] note in
                let info = note.userInfo ?? [:]
                MainActor.assumeIsolated { self?.receive(info, from: player) }
            }
            Task {
                // Cevap gelene kadar bildirim ulaştıysa o daha günceldir.
                if let state = await player.fetchState(), states[player] == nil {
                    update(state, for: player)
                }
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let player = app?.bundleIdentifier.flatMap(Player.init(rawValue:)) else { return }
            MainActor.assumeIsolated { self?.update(nil, for: player) }
        }
    }

    private func receive(_ info: [AnyHashable: Any], from player: Player) {
        if let new = player.state(from: info, previous: states[player]) {
            update(new, for: player)
        } else if var stopped = states[player] {
            stopped.position = stopped.position(at: Date())
            stopped.isPlaying = false
            update(stopped, for: player)
        }
    }

    private func update(_ new: PlayerState?, for source: Player) {
        states[source] = new

        // Öncelik: az önce çalmaya başlayan > zaten çalan > en son gösterilen.
        let chosen: Player?
        if new?.isPlaying == true {
            chosen = source
        } else if let playing = Player.allCases.first(where: { states[$0]?.isPlaying == true }) {
            chosen = playing
        } else {
            chosen = player.flatMap { states[$0] == nil ? nil : $0 } ?? (new == nil ? nil : source)
        }

        let next = chosen.flatMap { states[$0] }
        let trackChanged = chosen != player || next?.track.id != state?.track.id
        player = chosen
        state = next
        if trackChanged { loadArtwork() }
    }

    private func loadArtwork() {
        artworkTask?.cancel()
        guard let player, let track = state?.track else {
            artwork = nil
            return
        }
        artworkTask = Task {
            let image = await player.fetchArtwork(for: track)
            guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.45)) {
                artwork = image
                tint = image?.vividColor ?? .white
            }
        }
    }

    // MARK: Kontroller

    func togglePlayPause() { send("playpause") }
    func next() { send("next track") }
    func previous() { send("previous track") }

    func seek(to position: TimeInterval) {
        guard let player else { return }
        setPosition(position, for: player)
        send("set player position to \(String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), position))")
    }

    /// Uygulama içinde ileri sarılmış olabilir; ada açılırken gerçek konumla eşitle.
    func syncPosition() {
        guard let player, let trackID = state?.track.id else { return }
        Task {
            if let position = await player.fetchPosition(), states[player]?.track.id == trackID {
                setPosition(position, for: player)
            }
        }
    }

    func openPlayer() { player?.activate() }

    private func setPosition(_ position: TimeInterval, for target: Player) {
        states[target]?.position = position
        states[target]?.positionDate = Date()
        if target == player { state = states[target] }
    }

    private func send(_ command: String) {
        guard let player else { return }
        Task {
            let outcome = await Script.run(command, on: player) { _ in true }
            if case .failure(Script.notPermitted) = outcome {
                // Kullanıcı izni reddetmiş: düğme sessizce bozuk kalmasın, doğru ayarı aç.
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
            }
        }
    }
}

private extension NSImage {
    /// Kapağın en canlı rengi; siyah zeminde okunacak kadar parlatılır.
    var vividColor: Color? {
        let side = 24
        guard let image = cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }

        var sum = SIMD3<Double>(), total = 0.0
        for i in stride(from: 0, to: side * side * 4, by: 4) {
            let rgb = SIMD3(Double(data[i]), Double(data[i + 1]), Double(data[i + 2])) / 255
            let high = rgb.max(), low = rgb.min()
            let saturation = high > 0 ? (high - low) / high : 0
            let weight = saturation * saturation * high + 0.001
            sum += rgb * weight
            total += weight
        }
        let mean = sum / total
        let color = NSColor(srgbRed: mean.x, green: mean.y, blue: mean.z, alpha: 1)
        return Color(hue: color.hueComponent,
                     saturation: min(color.saturationComponent, 0.7),
                     brightness: max(color.brightnessComponent, 0.85))
    }
}
