import SwiftUI
import UniformTypeIdentifiers

/// The picture shared from a round: target with the arrows, score, a few stats and the
/// scorecard, laid out like the round summary. Rendered off-screen to a PNG.
struct RoundShareCard: View {
    let round: Round
    var accent: Color

    static let width: CGFloat = 390

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            hero
            VStack(alignment: .leading, spacing: 14) {
                stats
                ScorecardView(round: round)
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 22).fill(Theme.card))
                footer
            }
            .padding(.horizontal, 16)
        }
        .padding(.bottom, 20)
        .frame(width: Self.width)
        .background(Color.black)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            TargetFace(shots: round.imported ? [] : round.shots, currentEnd: nil, zoom: 1.3, dotSize: 11,
                       area: CGRect(x: 0, y: 46, width: Self.width, height: 230))
                .frame(width: Self.width, height: 350)
                .clipped()
                .overlay(LinearGradient(stops: [.init(color: .black.opacity(0.1), location: 0),
                                                .init(color: .black.opacity(0.25), location: 0.4),
                                                .init(color: .black.opacity(0.92), location: 0.74),
                                                .init(color: .black, location: 1)],
                                        startPoint: .top, endPoint: .bottom))
            VStack(alignment: .leading, spacing: 2) {
                Text(round.title).font(.system(size: 30, weight: .bold))
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(round.total)").font(.system(size: 56, weight: .bold, design: .rounded))
                    Text("/\(round.maxScore)").font(.system(size: 26, weight: .bold, design: .rounded))
                }
                .foregroundStyle(accent)
                Text(dateLine).font(.subheadline).foregroundStyle(Theme.secondaryText)
            }
            .padding(.horizontal, 20)
        }
    }

    private var stats: some View {
        let xs = round.shots.filter(\.isX).count
        let tens = round.shots.filter { $0.score == 10 }.count
        return HStack(spacing: 0) {
            stat("Avg Arrow", String(format: "%.1f", round.avgArrow))
            divider
            stat("X", "\(xs)")
            divider
            stat("10+X", "\(tens)")
            divider
            stat("Time", round.duration.clock)
        }
        .padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 22).fill(Theme.card))
    }

    private var divider: some View {
        Rectangle().fill(.white.opacity(0.12)).frame(width: 1, height: 34)
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(Theme.secondaryText)
            Text(value).font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(accent)
        }
        .frame(maxWidth: .infinity)
    }

    private var footer: some View {
        HStack {
            Text("\(round.faceCm) cm face · \(round.endsPlanned) ends × \(round.arrowsPerEnd)")
            Spacer()
            Label("Archery Scoring", systemImage: "target")
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(Theme.secondaryText)
        .padding(.horizontal, 4)
    }

    private var dateLine: String {
        round.startDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year().hour().minute())
    }

    /// The card as a PNG, at 3× so it's sharp in Messages and Photos.
    @MainActor
    static func render(_ round: Round, accent: Color) -> RoundImage? {
        let renderer = ImageRenderer(content: RoundShareCard(round: round, accent: accent))
        renderer.scale = 3
        renderer.isOpaque = true
        guard let image = renderer.uiImage, let png = image.pngData() else { return nil }
        let name = "\(round.distance)m Round \(round.total)"
        return RoundImage(png: png, preview: image, name: name)
    }
}

/// A rendered share card, offered to the share sheet as a PNG file (so it gets
/// Save Image, AirDrop and Messages like a photo, with a readable file name).
struct RoundImage: Transferable {
    let png: Data
    let preview: UIImage
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .png) { item in
            let url = URL.temporaryDirectory.appending(path: "\(item.name).png")
            try item.png.write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}
