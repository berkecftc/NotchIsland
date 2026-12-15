import SwiftUI

struct IslandView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var music: NowPlaying

    private var metrics: IslandModel.Metrics { model.metrics }
    private var isExpanded: Bool { model.phase == .expanded }
    private var isHidden: Bool { model.phase == .hidden }

    var body: some View {
        island
            .frame(width: metrics.size.width, height: metrics.size.height)
            .clipShape(NotchShape(topRadius: metrics.topRadius, bottomRadius: metrics.bottomRadius))
            .contentShape(Rectangle())
            .contextMenu { IslandMenu() }
            .shadow(color: .black.opacity(isExpanded ? 0.35 : 0), radius: 14, y: 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .environment(\.colorScheme, .dark)
    }

    private var island: some View {
        Color.black
            .overlay(alignment: .top) { details }
            .overlay(alignment: .topLeading) { artwork }
            .overlay(alignment: .topTrailing) { bars }
    }

    // Kapak ve çubuklar iki durumda da aynı görünümdür; kaybolup yeniden doğmak yerine
    // adayla birlikte yer değiştirip büyürler.

    private var artwork: some View {
        let side: CGFloat = isExpanded ? 56 : 22
        let paused = isExpanded && !music.isPlaying
        return Artwork(image: music.artwork, side: side, cornerRadius: isExpanded ? 12 : 6)
            .scaleEffect(isHidden ? 0.3 : paused ? 0.88 : 1)
            .opacity(isHidden ? 0 : 1)
            .blur(radius: isHidden ? 8 : 0)
            .offset(x: isExpanded ? 32 : 13,
                    y: isExpanded ? model.notch.height + 8 : (metrics.size.height - side) / 2)
            .animation(.spring(response: 0.4, dampingFraction: 0.7), value: music.isPlaying)
            .onTapGesture { if isExpanded { music.openPlayer() } }
    }

    private var bars: some View {
        BarsView(isPlaying: music.isPlaying && !isHidden, color: music.tint)
            .scaleEffect(isHidden ? 0.3 : isExpanded ? 1.2 : 0.9)
            .opacity(isHidden ? 0 : 1)
            .offset(x: isExpanded ? -34 : -14,
                    y: isExpanded ? model.notch.height + 28 : (metrics.size.height - BarsView.size.height) / 2)
            .allowsHitTesting(false)
    }

    private var details: some View {
        Details(music: music, isActive: isExpanded)
            .padding(.horizontal, 32)
            .padding(.top, model.notch.height + 8)
            .frame(width: max(IslandModel.expandedWidth, model.notch.width + 160))
            .fixedSize()
            .scaleEffect(isExpanded ? 1 : 0.82, anchor: .top)
            .blur(radius: isExpanded ? 0 : 12)
            .opacity(isExpanded ? 1 : 0)
            .animation(isExpanded ? Motion.contentIn : Motion.contentOut, value: isExpanded)
            .allowsHitTesting(isExpanded)
    }
}

private struct Artwork: View {
    var image: NSImage?
    var side: CGFloat
    var cornerRadius: CGFloat

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .id(ObjectIdentifier(image))
                    .transition(.blurReplace)
            } else {
                LinearGradient(colors: [Color(white: 0.30), Color(white: 0.18)], startPoint: .top, endPoint: .bottom)
                    .overlay {
                        Image(systemName: "music.note")
                            .resizable().scaledToFit()
                            .foregroundStyle(.white.opacity(0.7))
                            .padding(side * 0.27)
                    }
                    .transition(.blurReplace)
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

private struct Details: View {
    @ObservedObject var music: NowPlaying
    var isActive: Bool

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(music.state?.track.title ?? "")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                Text(music.state?.track.artist ?? "")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .lineLimit(1)
            .id(music.state?.track.id)
            .transition(.blurReplace)
            .animation(.smooth(duration: 0.35), value: music.state?.track.id)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 56)
            .padding(.leading, 56 + 12)
            .padding(.trailing, 36)

            ProgressRow(music: music, isActive: isActive)
                .padding(.top, 9)

            HStack(spacing: 34) {
                ControlButton(symbol: "backward.fill", size: 19, label: "Önceki parça", action: music.previous)
                ControlButton(symbol: music.isPlaying ? "pause.fill" : "play.fill", size: 27,
                              label: music.isPlaying ? "Duraklat" : "Çal", action: music.togglePlayPause)
                ControlButton(symbol: "forward.fill", size: 19, label: "Sonraki parça", action: music.next)
            }
            .padding(.top, 6)
        }
    }
}

private struct ProgressRow: View {
    @ObservedObject var music: NowPlaying
    var isActive: Bool
    @State private var dragFraction: Double?

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.1, paused: !isActive || !music.isPlaying)) { context in
            let duration = music.state?.track.duration ?? 0
            let position = dragFraction.map { $0 * duration }
                ?? music.state?.position(at: max(context.date, music.state?.positionDate ?? .distantPast)) ?? 0
            HStack(spacing: 10) {
                label(position).frame(width: 40, alignment: .leading)
                bar(fraction: duration > 0 ? position / duration : 0, duration: duration)
                label(position - duration).frame(width: 40, alignment: .trailing)
            }
        }
        .frame(height: 16)
    }

    private func label(_ seconds: TimeInterval) -> some View {
        let total = Int(abs(seconds).rounded(.down))
        let text = String(format: "%d:%02d", total / 60, total % 60)
        return Text(seconds < 0 ? "-" + text : text)
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.5))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    private func bar(fraction: Double, duration: TimeInterval) -> some View {
        GeometryReader { geo in
            let height: CGFloat = dragFraction == nil ? 5 : 8
            Capsule().fill(.white.opacity(0.22))
                .overlay(alignment: .leading) {
                    Rectangle().fill(.white.opacity(dragFraction == nil ? 0.75 : 1))
                        .frame(width: geo.size.width * min(max(fraction, 0), 1))
                }
                .clipShape(Capsule())
                .frame(height: height)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard duration > 0 else { return }
                        withAnimation(Motion.hover) {
                            dragFraction = min(max(value.location.x / geo.size.width, 0), 1)
                        }
                    }
                    .onEnded { _ in
                        if let dragFraction { music.seek(to: dragFraction * duration) }
                        withAnimation(Motion.hover) { dragFraction = nil }
                    })
        }
    }
}

private struct ControlButton: View {
    var symbol: String
    var size: CGFloat
    var label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace.downUp))
                .frame(width: 44, height: 38)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }

    private struct PressStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .background(Circle().fill(.white.opacity(configuration.isPressed ? 0.16 : 0)).frame(width: 44, height: 44))
                .scaleEffect(configuration.isPressed ? 0.84 : 1)
                .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
        }
    }
}
