import AppKit
import Combine
import SwiftUI

/// Pencereyi, imleci ve adanın ne zaman görüneceğini yönetir.
@MainActor
final class IslandController {
    private let music = NowPlaying()
    private let model = IslandModel()
    private let panel = IslandPanel()
    private var subscriptions: Set<AnyCancellable> = []
    private var monitors: [Any] = []
    private var exitTimer: Timer?
    private var expandTask: Task<Void, Never>?
    private var hideTask: Task<Void, Never>?

    /// Parça geçişlerindeki kısa duraklamalarda ada kapanıp açılmasın.
    private let pauseGrace: Duration = .seconds(1.5)

    func start() {
        let view = IslandHostingView(rootView: IslandView(model: model, music: music))
        view.sizingOptions = []
        panel.contentView = view

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.placeOnNotch(); self?.refresh() }
            .store(in: &subscriptions)

        music.$state
            .map { $0?.isPlaying }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &subscriptions)

        placeOnNotch()
        music.start()
    }

    // MARK: Görünürlük

    private var notchScreen: NSScreen? { NSScreen.screens.first { $0.safeAreaInsets.top > 0 } }

    private func placeOnNotch() {
        guard let screen = notchScreen else { return }
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            model.notch = CGSize(width: right.minX - left.maxX, height: screen.safeAreaInsets.top)
        }
        // Yayın taşması ve gölge için adadan büyük, saydam bir pencere.
        let size = CGSize(width: 520, height: 280)
        panel.setFrame(CGRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                              width: size.width, height: size.height), display: true)
    }

    private func refresh() {
        guard notchScreen != nil, music.state != nil else { return hide() }
        if music.isPlaying {
            hideTask?.cancel()
            hideTask = nil
            show()
        } else if model.phase != .hidden, model.phase != .expanded {
            hideAfterGrace()
        }
    }

    private func show() {
        guard model.phase == .hidden else { return }
        panel.orderFrontRegardless()
        trackMouse()
        // Önce çentikle aynı boyda bir kare çizilsin, sonra oradan büyüsün.
        DispatchQueue.main.async { [self] in
            guard model.phase == .hidden, music.isPlaying else { return }
            withAnimation(Motion.appear) { model.phase = .compact }
        }
    }

    private func hideAfterGrace() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: pauseGrace)
            guard !Task.isCancelled, !music.isPlaying, model.phase != .expanded else { return }
            hide()
        }
    }

    private func hide() {
        hideTask?.cancel()
        expandTask?.cancel()
        exitTimer?.invalidate()
        exitTimer = nil
        panel.ignoresMouseEvents = true
        guard model.phase != .hidden else { return }
        withAnimation(Motion.disappear, completionCriteria: .removed) {
            model.isHovering = false
            model.phase = .hidden
        } completion: { [self] in
            guard model.phase == .hidden else { return }
            panel.orderOut(nil)
            monitors.forEach(NSEvent.removeMonitor)
            monitors = []
        }
    }

    // MARK: İmleç

    private var isMouseInside: Bool {
        guard let screen = notchScreen else { return false }
        let size = model.metrics.size
        let slack: CGFloat = model.phase == .expanded ? 8 : 0
        // Üst kenarda imleç tam maxY değerine ulaşır; +1 onu da içeri alır.
        let rect = CGRect(x: screen.frame.midX - size.width / 2 - slack, y: screen.frame.maxY - size.height - slack,
                          width: size.width + slack * 2, height: size.height + slack + 1)
        return rect.contains(NSEvent.mouseLocation)
    }

    /// Yalnızca ada ekrandayken izlenir; müzik yokken uygulama tamamen uyur.
    private func trackMouse() {
        guard monitors.isEmpty else { return }
        let moved: (NSEvent) -> Void = { [weak self] _ in MainActor.assumeIsolated { self?.mouseMoved() } }
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: moved),
            NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { moved($0); return $0 },
        ].compactMap { $0 }
    }

    private func mouseMoved() {
        guard model.phase != .hidden, exitTimer == nil, isMouseInside else { return }
        mouseEntered()
    }

    private func mouseEntered() {
        panel.ignoresMouseEvents = false
        withAnimation(Motion.hover) { model.isHovering = true }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)

        // Menü çubuğuna giderken üstünden geçmek adayı açmasın.
        expandTask?.cancel()
        expandTask = Task {
            try? await Task.sleep(for: .milliseconds(140))
            guard !Task.isCancelled, model.phase == .compact else { return }
            music.syncPosition()
            withAnimation(Motion.expand) { model.phase = .expanded }
        }

        // Yalnızca imleç içerideyken çalışır. Varsayılan kipte olduğu için sağ tık menüsü
        // açıkken ateşlenmez ve ada menünün altından kapanmaz.
        exitTimer = Timer.scheduledTimer(withTimeInterval: 1 / 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isMouseInside, NSEvent.pressedMouseButtons == 0 else { return }
                self.mouseExited()
            }
        }
    }

    private func mouseExited() {
        exitTimer?.invalidate()
        exitTimer = nil
        expandTask?.cancel()
        panel.ignoresMouseEvents = true
        withAnimation(Motion.collapse) {
            model.isHovering = false
            if model.phase == .expanded { model.phase = .compact }
        }
        if !music.isPlaying { hideAfterGrace() }
    }
}

final class IslandPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
        animationBehavior = .none
        level = .mainMenu + 3
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    /// AppKit pencereleri menü çubuğunun altına iter; bizimki tam orada olmalı.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class IslandHostingView<Content: View>: NSHostingView<Content> {
    // Uygulama hiçbir zaman öne gelmediği için ilk tıklama doğrudan düğmeye gitmeli.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private extension NSWindow.Level {
    static func + (level: NSWindow.Level, offset: Int) -> NSWindow.Level { .init(rawValue: level.rawValue + offset) }
}
