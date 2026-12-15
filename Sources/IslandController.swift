import AppKit
import Combine
import SwiftUI

/// Pencereyi, imleci ve adanın ne zaman görüneceğini yönetir.
@MainActor
final class IslandController {
    private let music = NowPlaying()
    private let model = IslandModel()
    private let prefs = Preferences.shared
    private let airPodsMonitor = AirPodsMonitor()
    private let panel = IslandPanel()
    private var subscriptions: Set<AnyCancellable> = []
    private var monitors: [Any] = []
    private var exitTimer: Timer?
    private var expandTask: Task<Void, Never>?
    private var hideTask: Task<Void, Never>?
    /// Bildirim başladığı andan bittiği ana kadar doludur.
    private var airPodsTask: Task<Void, Never>?
    /// Pencere açıldı ama büyüme henüz başlamadı.
    private var isPresenting = false
    /// Ada büyükken bağlanan AirPods; kullanıcının elinin altındaki düğmeler kaymasın diye bekletilir.
    private var pendingAirPods: AirPods?
    private var isFullScreen = false

    func start() {
        let view = IslandHostingView(rootView: IslandView(model: model, music: music, prefs: prefs))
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

        prefs.objectWillChange
            .receive(on: RunLoop.main) // değişiklik yazıldıktan sonra
            .sink { [weak self] _ in self?.music.sourcesChanged(); self?.refresh() }
            .store(in: &subscriptions)

        NSApp.publisher(for: \.currentSystemPresentationOptions)
            .map { $0.contains(.fullScreen) }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.isFullScreen = $0; self?.refresh() }
            .store(in: &subscriptions)

        model.onTap = { [weak self] in self?.expand() }
        airPodsMonitor.onConnect = { [weak self] in self?.airPodsConnected($0) }
        airPodsMonitor.onBattery = { [weak self] in self?.updateAirPods($0) }

        placeOnNotch()
        music.start()
        airPodsMonitor.start()
    }

    // MARK: Görünürlük

    private var notchScreen: NSScreen? { NSScreen.screens.first { $0.safeAreaInsets.top > 0 } }

    private func placeOnNotch() {
        guard let screen = notchScreen else { return }
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            model.notch = CGSize(width: right.minX - left.maxX, height: screen.safeAreaInsets.top)
        }
        // Yayın taşması ve gölge için adadan büyük, saydam bir pencere.
        let size = CGSize(width: 620, height: 290)
        panel.setFrame(CGRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                              width: size.width, height: size.height), display: true)
    }

    private var isAllowed: Bool { notchScreen != nil && !(prefs.hideInFullScreen && isFullScreen) }
    private var canShowMusic: Bool { isAllowed && prefs.musicEnabled && music.state != nil }

    private func refresh() {
        guard isAllowed else { return hide() }
        // AirPods bildirimi süresi dolunca kendisi karar verir (bkz. `finishAirPods`).
        guard airPodsTask == nil else { return }
        guard canShowMusic else { return hide() }

        if music.isPlaying {
            hideTask?.cancel()
            hideTask = nil
            if model.phase == .hidden, !isPresenting { present(.compact) }
        } else if model.phase == .compact {
            if prefs.keepWhenPaused { hideTask?.cancel() } else { hideAfterDelay() }
        }
    }

    private func present(_ phase: IslandPhase) {
        isPresenting = true
        panel.orderFrontRegardless()
        trackMouse()
        // Önce çentikle aynı boyda bir kare çizilsin, sonra oradan büyüsün.
        DispatchQueue.main.async { [self] in
            guard isPresenting else { return } // bu arada `hide()` çağrılmış
            isPresenting = false
            withAnimation(Motion.appear) { model.phase = phase }
        }
    }

    /// Bekleme, parça geçişlerindeki kısa duraklamalarda adanın kapanıp açılmasını da önler.
    private func hideAfterDelay() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(prefs.pauseDelay))
            guard !Task.isCancelled, !music.isPlaying, !prefs.keepWhenPaused, model.phase == .compact else { return }
            hide()
        }
    }

    private func hide() {
        hideTask?.cancel()
        expandTask?.cancel()
        airPodsTask?.cancel()
        airPodsTask = nil
        pendingAirPods = nil
        exitTimer?.invalidate()
        exitTimer = nil
        panel.ignoresMouseEvents = true
        if isPresenting {
            isPresenting = false
            return removePanel()
        }
        guard model.phase != .hidden else { return }
        withAnimation(Motion.disappear, completionCriteria: .removed) {
            model.isHovering = false
            model.phase = .hidden
        } completion: { [self] in
            if model.phase == .hidden, !isPresenting { removePanel() }
        }
    }

    private func removePanel() {
        panel.orderOut(nil)
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    // MARK: AirPods

    /// Ayarlardaki "Çentikte Dene" düğmesi de bunu çağırır.
    func airPodsConnected(_ device: AirPods) {
        guard prefs.airPodsEnabled, isAllowed else { return }
        guard model.phase != .expanded else {
            pendingAirPods = device
            return
        }
        // İmleç takibini bırak: bildirim sırasında ada imleçle büyümez.
        stopHover()
        hideTask?.cancel()
        model.airPods = device
        if model.phase == .hidden {
            present(.airPods)
        } else {
            withAnimation(Motion.expand) {
                model.isHovering = false
                model.phase = .airPods
            }
        }
        airPodsTask?.cancel()
        airPodsTask = Task {
            try? await Task.sleep(for: .seconds(prefs.airPodsDuration))
            guard !Task.isCancelled else { return }
            finishAirPods()
        }
    }

    private func updateAirPods(_ device: AirPods) {
        if pendingAirPods?.address == device.address { pendingAirPods = device }
        guard model.airPods?.address == device.address else { return }
        withAnimation(.smooth(duration: 0.5)) { model.airPods = device }
    }

    private func finishAirPods() {
        airPodsTask = nil
        if canShowMusic, music.isPlaying || prefs.keepWhenPaused {
            withAnimation(Motion.collapse) { model.phase = .compact }
        } else {
            hide()
        }
    }

    // MARK: İmleç

    private var isMouseInside: Bool {
        guard let screen = notchScreen else { return false }
        let size = model.metrics(prefs).size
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
        guard model.isShowingMusic, exitTimer == nil, isMouseInside else { return }
        mouseEntered()
    }

    private func mouseEntered() {
        panel.ignoresMouseEvents = false
        withAnimation(Motion.hover) { model.isHovering = true }
        if prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }

        // Menü çubuğuna giderken üstünden geçmek adayı açmasın.
        expandTask?.cancel()
        if prefs.expandTrigger == .hover {
            expandTask = Task {
                try? await Task.sleep(for: .seconds(prefs.hoverDelay))
                guard !Task.isCancelled else { return }
                expand()
            }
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

    private func expand() {
        guard model.phase == .compact else { return }
        expandTask?.cancel()
        music.syncPosition()
        withAnimation(Motion.expand) { model.phase = .expanded }
    }

    private func stopHover() {
        exitTimer?.invalidate()
        exitTimer = nil
        expandTask?.cancel()
        panel.ignoresMouseEvents = true
    }

    private func mouseExited() {
        stopHover()
        withAnimation(Motion.collapse) {
            model.isHovering = false
            if model.phase == .expanded { model.phase = .compact }
        }
        if let device = pendingAirPods {
            pendingAirPods = nil
            airPodsConnected(device)
        } else {
            refresh()
        }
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
