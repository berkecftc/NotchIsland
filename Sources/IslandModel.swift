import SwiftUI

enum IslandPhase { case hidden, compact, expanded }

@MainActor
final class IslandModel: ObservableObject {
    @Published var phase: IslandPhase = .hidden
    /// İmleç adanın üstüne geldiği an, genişlemeden hemen önceki küçük "nefes".
    @Published var isHovering = false
    @Published var notch = CGSize(width: 185, height: 32)

    struct Metrics {
        var size: CGSize
        var topRadius: CGFloat
        var bottomRadius: CGFloat
    }

    static let wing: CGFloat = 42
    static let expandedWidth: CGFloat = 388

    var metrics: Metrics {
        switch phase {
        case .hidden:
            // Fiziksel çentikle birebir aynı: görünmez.
            Metrics(size: notch, topRadius: 0, bottomRadius: 9)
        case .compact:
            Metrics(size: CGSize(width: notch.width + Self.wing * 2 + (isHovering ? 10 : 0),
                                 height: notch.height + (isHovering ? 4 : 0)),
                    topRadius: 6, bottomRadius: isHovering ? 14 : 12)
        case .expanded:
            Metrics(size: CGSize(width: max(Self.expandedWidth, notch.width + 160),
                                 height: notch.height + 156),
                    topRadius: 14, bottomRadius: 34)
        }
    }
}

/// iPhone'daki hissi veren yaylar: açılırken hafif taşma, kapanırken daha tok.
enum Motion {
    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    static var appear: Animation { reduced ? .easeOut(duration: 0.2) : .spring(response: 0.50, dampingFraction: 0.62) }
    static var disappear: Animation { reduced ? .easeOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.92) }
    static var expand: Animation { reduced ? .easeOut(duration: 0.2) : .spring(response: 0.44, dampingFraction: 0.76) }
    static var collapse: Animation { reduced ? .easeOut(duration: 0.2) : .spring(response: 0.40, dampingFraction: 0.84) }
    static var hover: Animation { reduced ? .easeOut(duration: 0.1) : .spring(response: 0.28, dampingFraction: 0.65) }

    static let contentIn = Animation.smooth(duration: 0.34).delay(0.07)
    static let contentOut = Animation.smooth(duration: 0.16)
}

/// Üst köşeleri ekran kenarına içbükey akan, alt köşeleri yuvarlak çentik biçimi.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let top = max(0, min(topRadius, rect.height / 2))
        let bottom = max(0, min(bottomRadius, rect.height - top, rect.width / 2 - top))
        // Daireden daha yumuşak, Apple'ın sürekli eğrisine yakın köşe.
        let k: CGFloat = 0.64
        let left = rect.minX + top, right = rect.maxX - top

        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addCurve(to: CGPoint(x: left, y: rect.minY + top),
                   control1: CGPoint(x: rect.minX + top * k, y: rect.minY),
                   control2: CGPoint(x: left, y: rect.minY + top * (1 - k)))
        p.addLine(to: CGPoint(x: left, y: rect.maxY - bottom))
        p.addCurve(to: CGPoint(x: left + bottom, y: rect.maxY),
                   control1: CGPoint(x: left, y: rect.maxY - bottom * (1 - k)),
                   control2: CGPoint(x: left + bottom * (1 - k), y: rect.maxY))
        p.addLine(to: CGPoint(x: right - bottom, y: rect.maxY))
        p.addCurve(to: CGPoint(x: right, y: rect.maxY - bottom),
                   control1: CGPoint(x: right - bottom * (1 - k), y: rect.maxY),
                   control2: CGPoint(x: right, y: rect.maxY - bottom * (1 - k)))
        p.addLine(to: CGPoint(x: right, y: rect.minY + top))
        p.addCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                   control1: CGPoint(x: right, y: rect.minY + top * (1 - k)),
                   control2: CGPoint(x: rect.maxX - top * k, y: rect.minY))
        p.closeSubpath()
        return p
    }
}
