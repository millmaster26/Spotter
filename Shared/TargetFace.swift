import SwiftUI

/// Official World Archery 10-ring face drawn with Canvas.
/// `zoom` and `focus` (normalised target coordinates) let the same view power the
/// live target, pinch-zoom, the magnifier lens and summary close-ups while arrow
/// dots stay a constant on-screen size.
struct TargetFace: View {
    var shots: [Shot] = []
    var currentEnd: Int? = nil
    var zoom: CGFloat = 1
    var focus: CGPoint = .zero
    var dotSize: CGFloat? = nil
    var showEarlier: Bool = true
    /// Region (in this view's coordinates) the unzoomed target fits in. Lets the face
    /// draw full-bleed behind other UI while staying centred in its own slot.
    var area: CGRect? = nil

    var body: some View {
        Canvas { ctx, size in
            let geo = TargetGeometry(size: size, zoom: zoom, focus: focus, area: area)
            let R = geo.radius
            // Ring lines scale with the face but never drop to hairlines, which turned
            // to blur on the Watch's small target.
            let lw = max(1, min(1.5, R / 150))

            for k in 0..<10 {
                let r = R * CGFloat(10 - k) / 10
                let rect = CGRect(x: geo.origin.x - r, y: geo.origin.y - r, width: 2 * r, height: 2 * r)
                ctx.fill(Path(ellipseIn: rect), with: .color(Theme.faceRings[k]))
                let inBlack = k == 2 || k == 3
                ctx.stroke(Path(ellipseIn: rect.insetBy(dx: lw / 2, dy: lw / 2)),
                           with: .color(inBlack ? .white.opacity(0.85) : .black.opacity(0.8)), lineWidth: lw)
            }
            let xr = R * CGFloat(ScoringRules.xRadius)
            ctx.stroke(Path(ellipseIn: CGRect(x: geo.origin.x - xr, y: geo.origin.y - xr, width: 2 * xr, height: 2 * xr)),
                       with: .color(.black.opacity(0.8)), lineWidth: lw)
            var cross = Path()
            let cl = R * 0.012
            cross.move(to: CGPoint(x: geo.origin.x - cl, y: geo.origin.y)); cross.addLine(to: CGPoint(x: geo.origin.x + cl, y: geo.origin.y))
            cross.move(to: CGPoint(x: geo.origin.x, y: geo.origin.y - cl)); cross.addLine(to: CGPoint(x: geo.origin.x, y: geo.origin.y + cl))
            ctx.stroke(cross, with: .color(.black.opacity(0.8)), lineWidth: lw)

            let base = dotSize ?? max(6, min(size.width, size.height) * 0.04)
            for shot in shots {
                let isCurrent = currentEnd == nil || shot.end == currentEnd
                if !isCurrent && !showEarlier { continue }
                let p = geo.point(for: shot)
                let d = isCurrent ? base * 1.45 : base
                let rect = CGRect(x: p.x - d / 2, y: p.y - d / 2, width: d, height: d)
                ctx.fill(Path(ellipseIn: rect), with: .color(Theme.green.opacity(isCurrent ? 1 : 0.85)))
            }
        }
    }
}

/// Maps between view points and normalised target coordinates.
struct TargetGeometry {
    let size: CGSize
    let zoom: CGFloat
    let focus: CGPoint
    var area: CGRect? = nil

    private var slot: CGRect { area ?? CGRect(origin: .zero, size: size) }
    var baseRadius: CGFloat { min(slot.width, slot.height) / 2 * 0.96 }
    var radius: CGFloat { baseRadius * zoom }
    var center: CGPoint { CGPoint(x: slot.midX, y: slot.midY) }
    /// View position of the target's centre.
    var origin: CGPoint { CGPoint(x: center.x - focus.x * radius, y: center.y - focus.y * radius) }

    func point(for shot: Shot) -> CGPoint { point(x: shot.x, y: shot.y) }
    func point(x: Double, y: Double) -> CGPoint {
        CGPoint(x: origin.x + CGFloat(x) * radius, y: origin.y + CGFloat(y) * radius)
    }
    func normalized(_ p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x - origin.x) / radius, y: (p.y - origin.y) / radius)
    }
}

/// Small rounded cell showing an arrow value.
extension EnvironmentValues {
    /// Focus mode: arrow values are hidden while shooting.
    @Entry var scoresHidden = false
}

struct ArrowCell: View {
    @Environment(\.scoresHidden) private var scoresHidden
    var shot: Shot?
    var isNext: Bool = false
    var height: CGFloat = 44
    var corner: CGFloat = 12
    var font: Font = .system(size: 20, weight: .bold, design: .rounded)

    var body: some View {
        ZStack {
            if let shot, scoresHidden {
                // Plotted, but the value stays out of sight.
                RoundedRectangle(cornerRadius: corner).fill(.white.opacity(0.16))
                Text(shot.label).font(font).foregroundStyle(.white).blur(radius: 6).opacity(0.6)
            } else if let shot {
                let (bg, fg) = Theme.cellColors(score: shot.score)
                RoundedRectangle(cornerRadius: corner).fill(bg)
                Text(shot.label).font(font).foregroundStyle(fg)
            } else {
                RoundedRectangle(cornerRadius: corner).fill(.white.opacity(0.06))
                if isNext {
                    RoundedRectangle(cornerRadius: corner).strokeBorder(Theme.green, lineWidth: 2)
                }
            }
        }
        .frame(height: height)
    }
}

/// Small single-colour target used as a thumbnail in History (red) and Notes (blue).
struct MiniTarget: View {
    var shots: [Shot] = []
    var color: Color
    var dot: CGFloat = 3

    var body: some View {
        Canvas { ctx, size in
            let R = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - R, y: c.y - R, width: 2 * R, height: 2 * R)), with: .color(.black.opacity(0.55)))
            for k in 0..<5 {
                let r = R * 0.92 * CGFloat(5 - k) / 5
                let rect = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
                ctx.fill(Path(ellipseIn: rect), with: .color(color.opacity(0.12 + 0.14 * Double(k))))
                ctx.stroke(Path(ellipseIn: rect), with: .color(color.opacity(0.9)), lineWidth: 1)
            }
            let r0 = R * 0.92
            for s in shots.suffix(60) {
                let p = CGPoint(x: c.x + CGFloat(s.x) * r0, y: c.y + CGFloat(s.y) * r0)
                guard hypot(p.x - c.x, p.y - c.y) < R else { continue }
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - dot / 2, y: p.y - dot / 2, width: dot, height: dot)), with: .color(.white))
            }
        }
    }
}
