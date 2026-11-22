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

    var body: some View {
        Canvas { ctx, size in
            let geo = TargetGeometry(size: size, zoom: zoom, focus: focus)
            let R = geo.radius
            let lw = max(0.6, min(1.2, R / 220))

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

    var baseRadius: CGFloat { min(size.width, size.height) / 2 * 0.96 }
    var radius: CGFloat { baseRadius * zoom }
    var center: CGPoint { CGPoint(x: size.width / 2, y: size.height / 2) }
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
struct ArrowCell: View {
    var shot: Shot?
    var isNext: Bool = false
    var height: CGFloat = 44
    var corner: CGFloat = 12
    var font: Font = .system(size: 20, weight: .bold, design: .rounded)

    var body: some View {
        ZStack {
            if let shot {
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
