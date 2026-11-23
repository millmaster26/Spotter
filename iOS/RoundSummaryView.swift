import SwiftUI

/// Apple Workout–style round detail. Yellow with a Done button right after a round,
/// red with a back button when opened from History.
struct RoundSummaryView: View {
    let round: Round
    var accent: Color
    var onDone: (() -> Void)? = nil
    @State private var shareImage: RoundImage?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                hero
                VStack(alignment: .leading, spacing: Layout.cardSpacing) {
                    sectionHeader("Round Details")
                    details
                    if !round.imported {
                        sectionHeader("Plot")
                        GroupPlot(shots: round.shots).frame(height: 280)
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: Layout.cardRadius).fill(Theme.card))
                    }
                    sectionHeader("Scorecard")
                    ScorecardView(round: round)
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: Layout.cardRadius).fill(Theme.card))
                }
                .padding(.horizontal, Layout.margin)
                .padding(.bottom, onDone == nil ? 40 : 120)
            }
        }
        .ignoresSafeArea(edges: .top)
        .background(Color.black)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                // Shares a picture of the round; the one-line text is only a fallback while it renders.
                if let shareImage {
                    ShareLink(item: shareImage, preview: SharePreview(shareImage.name, image: Image(uiImage: shareImage.preview))) {
                        Image(systemName: "square.and.arrow.up").offset(y: -1.5)  // optically centred
                    }
                } else {
                    ShareLink(item: shareText) { Image(systemName: "square.and.arrow.up").offset(y: -1.5) }
                }
            }
        }
        .task(id: round.shots.count) { shareImage = RoundShareCard.render(round, accent: accent) }
        .overlay(alignment: .bottom) {
            if let onDone {
                Button(action: onDone) {
                    Text("Done").font(.headline).foregroundStyle(.black)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(Capsule().fill(Theme.yellow))
                        .shadow(color: Theme.yellow.opacity(0.35), radius: 18, y: 6)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16).padding(.bottom, 8)
            }
        }
    }

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            // Target centred on the bullseye (not the group), sitting above the title block.
            GeometryReader { geo in
                ZStack {
                    Color.black
                    TargetFace(shots: round.imported ? [] : round.shots, currentEnd: nil, zoom: 1.3, dotSize: 12,
                               area: CGRect(x: 0, y: 30, width: geo.size.width, height: geo.size.height * 0.62))
                }
            }
                .frame(height: 390)
                .clipped()
                .overlay(LinearGradient(stops: [.init(color: .black.opacity(0.15), location: 0),
                                                .init(color: .black.opacity(0.25), location: 0.35),
                                                .init(color: .black.opacity(0.92), location: 0.72),
                                                .init(color: .black, location: 1)],
                                        startPoint: .top, endPoint: .bottom))
            VStack(alignment: .leading, spacing: 3) {
                Text(round.title).font(.largeTitle.bold())
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(round.total)").font(.system(size: 32, weight: .bold, design: .rounded))
                    Text("/\(round.maxScore)").font(.system(size: 20, weight: .bold, design: .rounded))
                }
                .foregroundStyle(accent)
                Text(dateRange).foregroundStyle(Theme.secondaryText)
                if !round.isComplete {
                    HStack(spacing: 6) {
                        ProgressRing(progress: Double(round.completedEnds) / Double(max(1, round.endsPlanned)), color: accent)
                            .frame(width: 18, height: 18)
                        Text("Ended early · \(round.completedEnds) of \(round.endsPlanned) ends")
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
            }
            .padding(.horizontal, Layout.margin).padding(.bottom, 8)
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        // No chevron: these headers don't open anything.
        Text(title).font(.title2.bold())
            .padding(.top, Layout.sectionGap - Layout.cardSpacing)
    }

    private var details: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
            // One color (this screen's accent) for every value.
            GridRow {
                stat("Avg Arrow", String(format: "%.1f", round.avgArrow), accent)
                stat("Avg End", String(format: "%.1f", round.avgEnd), accent)
            }
            Divider().gridCellColumns(2)
            GridRow {
                stat("Arrows", "\(round.shots.count)", accent)
                stat("Duration", round.duration.clock, accent)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: Layout.cardRadius).fill(Theme.card))
    }

    private func stat(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
            Text(value).font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var dateRange: String {
        let start = round.startDate.formatted(date: .abbreviated, time: .shortened)
        let end = (round.endDate ?? .now).formatted(date: .omitted, time: .shortened)
        return "\(start) – \(end)"
    }

    private var shareText: String {
        "\(round.title): \(round.total)/\(round.maxScore) · avg arrow \(String(format: "%.1f", round.avgArrow))"
    }
}

/// Target zoomed onto the arrow group, with a ring around 80% of arrows.
struct GroupPlot: View {
    let shots: [Shot]
    var zoomFactor: CGFloat? = nil
    var showGroup = true

    var body: some View {
        GeometryReader { geo in
            let (center, spread) = groupStats
            let zoom = zoomFactor ?? max(1, min(3, 0.55 / max(0.12, spread)))
            let g = TargetGeometry(size: geo.size, zoom: zoom, focus: center)
            ZStack {
                Color.black
                TargetFace(shots: shots, currentEnd: nil, zoom: zoom, focus: center, dotSize: 12)
                if showGroup && !shots.isEmpty {
                    let r = spread * g.radius
                    Circle().fill(.white.opacity(0.08))
                        .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1.5))
                        .frame(width: r * 2, height: r * 2)
                        .position(g.point(x: center.x, y: center.y))
                    Circle().fill(.white).frame(width: 10, height: 10)
                        .shadow(color: .black.opacity(0.5), radius: 3, y: 1)
                        .position(g.point(x: center.x, y: center.y))
                }
            }
        }
    }

    private var groupStats: (CGPoint, Double) {
        guard !shots.isEmpty else { return (.zero, 0.3) }
        let mx = shots.map(\.x).reduce(0, +) / Double(shots.count)
        let my = shots.map(\.y).reduce(0, +) / Double(shots.count)
        let d = shots.map { (($0.x - mx) * ($0.x - mx) + ($0.y - my) * ($0.y - my)).squareRoot() }.sorted()
        let r80 = d[min(d.count - 1, Int(Double(d.count) * 0.8))] + 0.03
        return (CGPoint(x: mx, y: my), r80)
    }
}

struct ProgressRing: View {
    var progress: Double
    var color: Color
    var lineWidth: CGFloat = 3.5

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.25), lineWidth: lineWidth)
            Circle().trim(from: 0, to: progress).stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}
