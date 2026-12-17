import AppKit
import Combine
import SwiftUI

/// Pencereyi, imleci ve adanın ne zaman görüneceğini yönetir.
@MainActor
final class IslandController {
    private let music = NowPlaying()
    private let model = IslandModel()
    private let prefs = Preferences.shared
    let shelf = ShelfStore()
    private let airPodsMonitor = AirPodsMonitor()
    private let dragMonitor = FileDragMonitor()
    private let panel = IslandPanel()
    private var subscriptions: Set<AnyCancellable> = []
    private var monitors: [Any] = []
    private var exitTimer: Timer?
    private var expandTask: Task<Void, Never>?
    private var hideTask: Task<Void, Never>?
    /// Bildirim başladığı andan bittiği ana kadar doludur.
    private var airPodsTask: Task<Void, Never>?
    /// Pencere açıldı ama büyüme henüz başlamadı; başlayınca bu duruma geçilecek.
    private var presenting: IslandPhase?
    /// Ada büyükken bağlanan AirPods; kullanıcının elinin altındaki düğmeler kaymasın diye bekletilir.
    private var pendingAirPods: AirPods?
    private var isFullScreen = false
    private var airDropBatch: (waiting: Set<UUID>, urls: [URL]) = ([], [])

    func start() {
        let view = IslandHostingView(rootView: IslandView(model: model, music: music, shelf: shelf, prefs: prefs))
        view.sizingOptions = []
        let container = DropContainerView()
        container.addSubview(view)
        view.autoresizingMask = [.width, .height]
        container.onTarget = { [weak self] in self?.dropTargetChanged($0) ?? false }
        container.onDrop = { [weak self] in self?.drop($0, at: $1) ?? false }
        panel.contentView = container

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

        shelf.$items.combineLatest(shelf.$pending)
            .map { $0.isEmpty && $1.isEmpty }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &subscriptions)

        // Raftan dışarı sürüklenen dosya, çentiğe yeni bir dosya geliyormuş gibi algılanmasın.
        NotificationCenter.default.publisher(for: FileDragView.didEndDragging)
            .sink { [weak self] _ in self?.dragMonitor.sync() }
            .store(in: &subscriptions)

        NSApp.publisher(for: \.currentSystemPresentationOptions)
            .map { $0.contains(.fullScreen) }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.isFullScreen = $0; self?.refresh() }
            .store(in: &subscriptions)

        model.onTap = { [weak self] in self?.expand() }
        model.onSwitch = { [weak self] in self?.open($0) }
        dragMonitor.isNearNotch = { [weak self] in self?.isDragNearNotch ?? false }
        dragMonitor.onMove = { [weak self] in self?.fileDragMoved() }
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

    /// Gösterilecek müzik yokken adanın hâli.
    private var idlePhase: IslandPhase {
        isAllowed && prefs.shelfEnabled && prefs.shelfIcon && !(shelf.items.isEmpty && shelf.pending.isEmpty) ? .shelfCompact : .hidden
    }

    private func refresh() {
        dragMonitor.isEnabled = prefs.shelfEnabled && isAllowed
        guard isAllowed else { return hide() }
        // AirPods bildirimi süresi dolunca kendisi karar verir (bkz. `finishAirPods`).
        guard airPodsTask == nil else { return }
        let phase = presenting ?? model.phase
        if phase == .shelf, prefs.shelfEnabled { return }

        if canShowMusic {
            if music.isPlaying {
                hideTask?.cancel()
                hideTask = nil
                if phase != .compact, phase != .expanded { go(to: .compact) }
                return
            }
            if phase == .expanded { return }
            if phase == .compact {
                if prefs.keepWhenPaused { hideTask?.cancel() } else { hideAfterDelay() }
                return
            }
        }
        if phase != idlePhase { go(to: idlePhase) }
    }

    /// Bütün durum geçişleri buradan yapılır.
    private func go(to phase: IslandPhase) {
        guard phase != .hidden else { return hide() }
        guard model.phase != .hidden else { return present(phase) }
        let grows = phase == .expanded || phase == .shelf || phase == .airPods
        withAnimation(grows ? Motion.expand : Motion.collapse) {
            if phase == .airPods || !grows { model.isHovering = false }
            model.phase = phase
        }
    }

    private func present(_ phase: IslandPhase) {
        let isStarted = presenting != nil
        presenting = phase
        guard !isStarted else { return }
        panel.orderFrontRegardless()
        trackMouse()
        // Önce çentikle aynı boyda bir kare çizilsin, sonra oradan büyüsün.
        DispatchQueue.main.async { [self] in
            guard let phase = presenting else { return } // bu arada `hide()` çağrılmış
            presenting = nil
            withAnimation(Motion.appear) { model.phase = phase }
        }
    }

    /// Bekleme, parça geçişlerindeki kısa duraklamalarda adanın kapanıp açılmasını da önler.
    private func hideAfterDelay() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(prefs.pauseDelay))
            guard !Task.isCancelled, !music.isPlaying, !prefs.keepWhenPaused, model.phase == .compact else { return }
            go(to: idlePhase)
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
        if presenting != nil {
            presenting = nil
            return removePanel()
        }
        guard model.phase != .hidden else { return }
        withAnimation(Motion.disappear, completionCriteria: .removed) {
            model.isHovering = false
            model.phase = .hidden
        } completion: { [self] in
            if model.phase == .hidden, presenting == nil { removePanel() }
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
        guard !model.isOpen, presenting != .shelf else {
            pendingAirPods = device
            return
        }
        // İmleç takibini bırak: bildirim sırasında ada imleçle büyümez.
        stopHover()
        hideTask?.cancel()
        model.airPods = device
        go(to: .airPods)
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
        go(to: canShowMusic && (music.isPlaying || prefs.keepWhenPaused) ? .compact : idlePhase)
    }

    // MARK: Dosya sürükleme

    /// Kapalıyken çentiğin çevresi, açıkken adanın tamamı.
    private var isDragNearNotch: Bool {
        guard let screen = notchScreen else { return false }
        let isShelf = model.phase == .shelf || presenting == .shelf
        let size = isShelf ? CGSize(width: model.expandedWidth(prefs) + 40, height: model.notch.height + ShelfLayout.height + 20)
                           : CGSize(width: model.notch.width + 160, height: model.notch.height + 36)
        return CGRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                      width: size.width, height: size.height + 1).contains(NSEvent.mouseLocation)
    }

    private func fileDragMoved() {
        let isShelf = model.phase == .shelf || presenting == .shelf
        if isDragNearNotch, !isShelf {
            if prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
            open(.shelf)
        } else if !isDragNearNotch, isShelf {
            mouseExited()
        }
    }

    /// `false` dönerse dosya kabul edilmez.
    private func dropTargetChanged(_ target: DropTarget?) -> Bool {
        let zone = target.map { model.zone(atOffset: $0.offset, prefs) }
        // Raftaki dosya yine rafa bırakılamaz ama AirDrop'a bırakılabilir.
        let accepted = model.phase == .shelf && !(target?.isFromShelf == true && zone == .shelf)
        let new = accepted ? zone : nil
        if model.dropZone != new { model.dropZone = new }
        return new != nil
    }

    private func drop(_ pasteboard: NSPasteboard, at target: DropTarget) -> Bool {
        defer { model.dropZone = nil }
        guard dropTargetChanged(target) else { return false }
        let zone = model.zone(atOffset: target.offset, prefs)
        let (urls, pending) = DropImporter.receive(pasteboard) { [weak self] delivery, url in
            self?.arrived(delivery, url, at: zone)
        }
        guard !urls.isEmpty || !pending.isEmpty else { return false }
        shelf.expect(pending)
        switch zone {
        case .shelf:
            if !urls.isEmpty { shelf.add(urls) }
        case .airDrop:
            airDropBatch = (Set(pending), urls)
            sendAirDropBatch()
        }
        return true
    }

    private func arrived(_ delivery: UUID, _ url: URL?, at zone: DropZone) {
        // Beklenenden fazla ya da geç gelen dosya kaybolmasın, rafa düşsün.
        guard zone == .airDrop, airDropBatch.waiting.remove(delivery) != nil else { return shelf.arrived(delivery, url) }
        shelf.arrived(delivery, nil)
        if let url { airDropBatch.urls.append(url) }
        sendAirDropBatch()
    }

    /// Birlikte bırakılan fotoğraflar tek AirDrop penceresinde gitsin diye hepsi beklenir.
    private func sendAirDropBatch() {
        guard airDropBatch.waiting.isEmpty, !airDropBatch.urls.isEmpty else { return }
        let urls = airDropBatch.urls
        airDropBatch.urls = []
        // Dosyanın geldiği uygulama, sürükleme bitene kadar bekler; pencereyi sonra aç.
        DispatchQueue.main.async { AirDrop.shared.send(urls) }
    }

    // MARK: İmleç

    private var isMouseInside: Bool {
        guard let screen = notchScreen else { return false }
        let size = model.metrics(prefs).size
        let slack: CGFloat = model.isOpen ? 8 : 0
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
            // Kaydırma, imlecin altındaki pencereye gelir; ada yalnızca imleç üzerindeyken olayları alır.
            NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                nonisolated(unsafe) let scroll = event
                let used = MainActor.assumeIsolated { self?.scrolled(scroll) == true }
                return used ? nil : event
            },
        ].compactMap { $0 }
    }

    // MARK: Kaydırarak şarkı değiştirme

    /// Bir hareket boyunca parmakların toplam yolu. Tek harekette yalnızca bir kez şarkı değişir.
    private var swipe: (x: CGFloat, y: CGFloat, fired: Bool)?
    private static let swipeThreshold: CGFloat = 46

    /// Olayı ada kullandıysa `true` döner.
    func scrolled(_ event: NSEvent) -> Bool {
        // Momentum, parmaklar kalktıktan sonraki kaymadır; yeni bir hareket sayılmaz.
        if event.momentumPhase != [] { return prefs.swipeToSkip && (swipe != nil || isMouseInside && model.isShowingMusic) }
        guard prefs.swipeToSkip, model.isShowingMusic, event.hasPreciseScrollingDeltas else {
            endSwipe()
            return false
        }
        if event.phase == .began || event.phase == .mayBegin {
            swipe = isMouseInside ? (0, 0, false) : nil
        }
        guard var current = swipe else { return false }
        if event.phase == .ended || event.phase == .cancelled {
            endSwipe()
            return true
        }
        // Doğal kaydırma açıkken değerler parmakla aynı yöndedir; kapalıyken terstir.
        let sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
        current.x += event.scrollingDeltaX * sign
        current.y += event.scrollingDeltaY * sign
        swipe = current
        // Dikey kaydırma bir şey değiştirmez.
        guard abs(current.x) > abs(current.y) * 1.2 else { return true }

        // Parmakları izler ama kenara yapışık kalmaz: yol uzadıkça direnç artar.
        let pull = min(abs(current.x), 160)
        withAnimation(.interactiveSpring(response: 0.18, dampingFraction: 0.86)) {
            model.swipeOffset = (current.x < 0 ? -1 : 1) * 14 * (1 - exp(-pull / 60))
        }
        if !current.fired, abs(current.x) > Self.swipeThreshold {
            swipe?.fired = true
            if prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
            if current.x < 0 { music.next() } else { music.previous() }
        }
        return true
    }

    private func endSwipe() {
        swipe = nil
        guard model.swipeOffset != 0 else { return }
        withAnimation(.spring(response: 0.38, dampingFraction: 0.62)) { model.swipeOffset = 0 }
    }

    private func mouseMoved() {
        guard model.isShowingMusic || model.phase == .shelfCompact, exitTimer == nil, isMouseInside else { return }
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

        startExitTimer()
    }

    private func startExitTimer() {
        // Yalnızca imleç içerideyken çalışır. Varsayılan kipte olduğu için sağ tık menüsü
        // açıkken ateşlenmez ve ada menünün altından kapanmaz.
        exitTimer?.invalidate()
        exitTimer = Timer.scheduledTimer(withTimeInterval: 1 / 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isMouseInside, NSEvent.pressedMouseButtons == 0 else { return }
                self.mouseExited()
            }
        }
    }

    private func expand() {
        switch model.phase {
        case .compact: open(.expanded)
        case .shelfCompact: open(.shelf)
        default: break
        }
    }

    /// Büyük hâllerden birini açar ve imleç ayrılana kadar açık tutar.
    private func open(_ phase: IslandPhase) {
        expandTask?.cancel()
        hideTask?.cancel()
        airPodsTask?.cancel()
        airPodsTask = nil
        if phase == .expanded { music.syncPosition() }
        if phase == .shelf { shelf.revalidate() }
        panel.ignoresMouseEvents = false
        go(to: phase)
        startExitTimer()
    }

    private func stopHover() {
        endSwipe()
        exitTimer?.invalidate()
        exitTimer = nil
        expandTask?.cancel()
        panel.ignoresMouseEvents = true
    }

    private func mouseExited() {
        let wasOpen = model.isOpen || presenting == .shelf
        // Büyük müzik görünümü, müzik duraklamış olsa da önce küçülür; gizlenmeye `refresh` karar verir.
        let keepsMusic = canShowMusic && (music.isPlaying || prefs.keepWhenPaused || model.phase == .expanded)
        let device = pendingAirPods
        stopHover()
        model.dropZone = nil
        if wasOpen {
            go(to: keepsMusic ? .compact : idlePhase)
        } else {
            withAnimation(Motion.collapse) { model.isHovering = false }
        }
        pendingAirPods = nil
        if let device { airPodsConnected(device) } else { refresh() }
    }
}

struct DropTarget {
    /// Adanın ortasına göre yatay konum.
    var offset: CGFloat
    var isFromShelf: Bool
}

/// Adaya bırakılan dosyaları karşılar.
final class DropContainerView: NSView {
    var onTarget: (DropTarget?) -> Bool = { _ in false }
    var onDrop: (NSPasteboard, DropTarget) -> Bool = { _, _ in false }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes(DropImporter.acceptedTypes)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func target(_ info: any NSDraggingInfo) -> DropTarget {
        DropTarget(offset: convert(info.draggingLocation, from: nil).x - bounds.midX, isFromShelf: info.draggingSource is FileDragView)
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard onTarget(target(sender)) else { return [] }
        // Kaynağın izin verdiği bir işlem seçilmeli; dosyanın aslına hiçbir durumda dokunulmaz.
        let allowed = sender.draggingSourceOperationMask
        return allowed.contains(.copy) ? .copy : allowed.contains(.generic) ? .generic : allowed.intersection(.link)
    }
    override func draggingExited(_ sender: (any NSDraggingInfo)?) { _ = onTarget(nil) }
    override func draggingEnded(_ sender: any NSDraggingInfo) { _ = onTarget(nil) }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        onDrop(sender.draggingPasteboard, target(sender))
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
