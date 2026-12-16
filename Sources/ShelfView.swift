import SwiftUI

struct ShelfView: View {
    @ObservedObject var shelf: ShelfStore
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    var showsMusicButton: Bool

    private var isVisible: Bool { model.phase == .shelf }

    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: model.notch.height)
            HStack(spacing: ShelfLayout.gap) {
                files
                if prefs.shelfAirDrop { airDrop.frame(width: ShelfLayout.airDropWidth) }
            }
            .frame(height: ShelfLayout.tileHeight)
            .padding(.top, 8)
        }
        .padding(.horizontal, ShelfLayout.inset)
    }

    // Çentiğin iki yanındaki boşluklar.
    private var header: some View {
        HStack {
            if showsMusicButton {
                HeaderButton(symbol: "music.note", label: "Müziğe dön") { model.onSwitch(.expanded) }
            }
            Spacer()
            if !shelf.items.isEmpty {
                HeaderButton(symbol: "trash", label: "Rafı boşalt") {
                    withAnimation(Motion.hover) { shelf.clear() }
                }
            }
        }
    }

    private var files: some View {
        let isEmpty = shelf.items.isEmpty && shelf.pending.isEmpty
        return Tile(isTargeted: model.dropZone == .shelf, isDashed: isEmpty) {
            if isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 22))
                    Text("Dosya veya resim bırak").font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(.white.opacity(model.dropZone == .shelf ? 0.95 : 0.55))
                .transition(.blurReplace)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        if shelf.items.count > 1 {
                            ShelfTile(image: nil, name: "Tümü (\(shelf.items.count))", items: shelf.items, shelf: shelf, isActive: isVisible)
                        }
                        ForEach(shelf.items) { item in
                            ShelfTile(image: item.image, name: item.name, items: [item], shelf: shelf, isActive: isVisible)
                                .transition(.scale(scale: 0.6).combined(with: .opacity))
                        }
                        if !shelf.pending.isEmpty {
                            VStack(spacing: 5) {
                                ProgressView().controlSize(.small).frame(width: 46, height: 46)
                                Text("Alınıyor…").font(.system(size: 10)).foregroundStyle(.white.opacity(0.6))
                            }
                            .frame(width: 62, height: 84)
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                        }
                    }
                    .padding(.horizontal, 8)
                    .frame(maxHeight: .infinity)
                }
                .transition(.blurReplace)
            }
        }
        .animation(Motion.hover, value: shelf.items.map(\.id))
        .animation(Motion.hover, value: shelf.pending)
    }

    private var airDrop: some View {
        Button { AirDrop.shared.send(shelf.urls) } label: {
            Tile(isTargeted: model.dropZone == .airDrop, isDashed: false, tint: .blue) {
                VStack(spacing: 6) {
                    Image(systemName: "dot.radiowaves.up.forward")
                        .font(.system(size: 22, weight: .medium))
                        .symbolEffect(.variableColor.iterative, isActive: model.dropZone == .airDrop)
                    Text("AirDrop").font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(model.dropZone == .airDrop ? .white : Color(red: 0.36, green: 0.68, blue: 1))
            }
        }
        .buttonStyle(.plain)
        .help(shelf.items.isEmpty ? "Göndermek için dosyayı buraya bırak" : "Raftaki bütün dosyaları gönder")
    }
}

enum ShelfLayout {
    static let inset: CGFloat = 28
    static let gap: CGFloat = 8
    static let airDropWidth: CGFloat = 92
    static let tileHeight: CGFloat = 100
    /// Çentiğin altında kalan bölüm.
    static let height: CGFloat = 8 + tileHeight + 16
}

/// Müzik yokken, rafta dosya bulunduğunu gösteren küçük hâl.
struct ShelfCompact: View {
    var count: Int

    var body: some View {
        HStack {
            Image(systemName: "tray.full.fill")
                .font(.system(size: 13))
                .foregroundStyle(.white)
                .frame(width: 24)
            Spacer()
            Text("\(count)")
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.8))
                .contentTransition(.numericText())
                .frame(width: 24)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rafta \(count) dosya var")
    }
}

struct HeaderButton: View {
    var symbol: String
    var label: String
    var count: Int?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                if let count { Text("\(count)").monospacedDigit() }
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white.opacity(0.75))
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(.white.opacity(0.12), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label)
    }
}

private struct Tile<Content: View>: View {
    var isTargeted: Bool
    var isDashed: Bool
    var tint: Color = .white
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        ZStack { content }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(tint.opacity(isTargeted ? (tint == .white ? 0.2 : 0.75) : tint == .white ? 0.08 : 0.2), in: shape)
            .overlay {
                shape.strokeBorder(.white.opacity(isTargeted ? 0.6 : isDashed ? 0.28 : 0),
                                   style: .init(lineWidth: 1.5, dash: isDashed ? [6, 5] : []))
            }
            .clipShape(shape)
            .contentShape(shape)
            .scaleEffect(isTargeted ? 1.03 : 1)
            .animation(Motion.hover, value: isTargeted)
    }
}

private struct ShelfTile: View {
    /// `nil` ise bütün dosyaları birden taşıyan "Tümü" kutusudur.
    var image: NSImage?
    var name: String
    var items: [ShelfItem]
    var shelf: ShelfStore
    var isActive: Bool
    @State private var isHovering = false

    var body: some View {
        VStack(spacing: 5) {
            Group {
                if let image {
                    Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                } else {
                    Image(systemName: "square.stack.3d.up.fill").font(.system(size: 26)).foregroundStyle(.white.opacity(0.8))
                }
            }
            .frame(width: 46, height: 46)
            Text(name)
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.8))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 4)
        .frame(width: 62, height: 84) // sıradaki dosyanın ucu görünsün, kaydırılabildiği anlaşılsın
        .background(.white.opacity(isHovering ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay { FileDragSource(items: items, shelf: shelf, isActive: isActive) }
        .overlay(alignment: .topTrailing) {
            if isHovering, image != nil {
                Button { shelf.remove(Set(items.map(\.id))) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color(white: 0.35))
                }
                .buttonStyle(.plain)
                .padding(3)
                .accessibilityLabel("\(name) dosyasını raftan kaldır")
            }
        }
        .onHover { isHovering = $0 }
        .animation(.smooth(duration: 0.15), value: isHovering)
        .help(image == nil ? "Bütün dosyaları birlikte sürükle" : name)
    }
}

/// Dosyayı raftan dışarı sürükler. SwiftUI'ın `onDrag`'i birden çok dosyayı ve sürüklemenin
/// sonucunu desteklemediği için AppKit kullanılır.
private struct FileDragSource: NSViewRepresentable {
    var items: [ShelfItem]
    var shelf: ShelfStore
    var isActive: Bool

    func makeNSView(context: Context) -> FileDragView { FileDragView() }
    func updateNSView(_ view: FileDragView, context: Context) {
        view.items = items
        view.shelf = shelf
        view.isActive = isActive
    }
}

final class FileDragView: NSView, NSDraggingSource {
    /// Sürükleme bitince denetleyicinin haberi olsun diye.
    static let didEndDragging = Notification.Name("NotchIsland.shelfDragEnded")

    var items: [ShelfItem] = []
    weak var shelf: ShelfStore?
    var isActive = false
    private var start: NSPoint?

    override func hitTest(_ point: NSPoint) -> NSView? { isActive ? super.hitTest(point) : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) { start = event.locationInWindow }

    override func mouseDragged(with event: NSEvent) {
        guard let start, hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > 3 else { return }
        self.start = nil
        let dragging = items.enumerated().map { index, item in
            let drag = NSDraggingItem(pasteboardWriter: item.url as NSURL)
            let shift = CGFloat(min(index, 4)) * 4
            drag.setDraggingFrame(CGRect(x: bounds.midX - 23 + shift, y: bounds.midY - 18 - shift, width: 46, height: 46), contents: item.image)
            return drag
        }
        guard !dragging.isEmpty else { return }
        beginDraggingSession(with: dragging, event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        if start != nil, event.clickCount == 2 { open() }
        start = nil
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: "Aç", action: #selector(open), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Finder'da Göster", action: #selector(reveal), keyEquivalent: "").target = self
        menu.addItem(withTitle: "AirDrop ile Gönder…", action: #selector(airDrop), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Raftan Kaldır", action: #selector(removeFromShelf), keyEquivalent: "").target = self
        return menu
    }

    @objc private func open() { items.forEach { NSWorkspace.shared.open($0.url) } }
    @objc private func reveal() { NSWorkspace.shared.activateFileViewerSelecting(items.map(\.url)) }
    @objc private func airDrop() { AirDrop.shared.send(items.map(\.url)) }
    @objc private func removeFromShelf() { shelf?.remove(Set(items.map(\.id))) }

    // Yalnızca kopyalama ve bağlantı: raftan sürüklemek asıl dosyayı yerinden oynatmaz.
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        [.copy, .link]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        if !operation.isEmpty, Preferences.shared.shelfRemoveAfterDrag { removeFromShelf() }
        NotificationCenter.default.post(name: Self.didEndDragging, object: nil)
    }
}
