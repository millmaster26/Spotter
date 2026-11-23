import Foundation
import SwiftData

/// Turns parsed CSV rows into rounds. Most files have scores but not where each arrow hit,
/// so arrows are placed on the right ring for their score (scorecards and totals are exact)
/// and the round is marked `imported` so no plot is drawn for it. When the file has arrow
/// coordinates (RISE does) those are used, nudged onto the ring the app scored, and the
/// plot is shown.
enum CSVImport {
    struct Summary {
        var imported = 0
        var duplicates = 0
        var skippedRows: [Int] = []
        var missingColumns: [String] = []

        var message: String {
            if !missingColumns.isEmpty {
                return "The file needs \(missingColumns.joined(separator: ", ")) columns. Check the first row has headers like Date, Distance, Score."
            }
            var parts = ["Imported \(imported) round\(imported == 1 ? "" : "s")."]
            if duplicates > 0 { parts.append("\(duplicates) already in History were skipped.") }
            if !skippedRows.isEmpty {
                let lines = skippedRows.prefix(5).map(String.init).joined(separator: ", ")
                parts.append("Couldn't read line\(skippedRows.count == 1 ? "" : "s") \(lines)\(skippedRows.count > 5 ? "…" : "").")
            }
            return parts.joined(separator: " ")
        }
    }

    @MainActor
    static func importCSV(_ text: String, into ctx: ModelContext) -> Summary {
        let parsed = CSVRoundParser.parse(text)
        var summary = Summary(skippedRows: parsed.skippedRows, missingColumns: parsed.missingColumns)
        let existing = (try? ctx.fetch(FetchDescriptor<Round>())) ?? []

        for p in parsed.rounds {
            let round = makeRound(p)
            let isDuplicate = existing.contains {
                $0.distance == round.distance && $0.total == round.total
                    && abs($0.startDate.timeIntervalSince(round.startDate)) < 60
            }
            if isDuplicate { summary.duplicates += 1; continue }
            ctx.insert(round)
            if let text = p.notes {
                ctx.insert(Note(body: text, created: round.startDate, roundID: round.id,
                                linkLabel: "\(round.distance) m Round"))
            }
            summary.imported += 1
        }
        try? ctx.save()
        return summary
    }

    static func makeRound(_ p: CSVRoundParser.ParsedRound) -> Round {
        let ape = max(1, p.arrowsPerEnd ?? (p.distance <= 25 ? 3 : 6))
        var values = p.arrows
        var xs = p.xs
        var ends: Int

        if values.isEmpty {
            // Only a total: spread it evenly over the round's arrows.
            let total = max(0, p.total ?? 0)
            ends = max(1, p.ends ?? (p.distance <= 25 ? 10 : 12))
            while ends * ape * 10 < total { ends += 1 }
            let n = ends * ape
            values = Array(repeating: total / n, count: n)
            for i in 0..<(total % n) { values[i] += 1 }
            values.sort(by: >)
            let xCount = min(p.xCount ?? 0, values.filter { $0 == 10 }.count)
            xs = values.indices.map { $0 < xCount }
        } else {
            ends = max(p.ends ?? 0, Int((Double(values.count) / Double(ape)).rounded(.up)))
        }

        let hasEnds = p.arrowEnds.count == values.count
        let hasPositions = p.positions.count == values.count
        if hasEnds { ends = max(ends, (p.arrowEnds.max() ?? 0) + 1) }
        let shots = values.enumerated().map { i, v -> Shot in
            let isX = i < xs.count && xs[i]
            let (x, y) = place(hasPositions ? p.positions[i] : nil, value: v, isX: isX, index: i)
            return Shot(end: hasEnds ? p.arrowEnds[i] : i / ape, x: x, y: y)
        }
        let face = p.faceCm ?? (p.distance <= 25 ? 40 : 122)
        let round = Round(startDate: p.date, distance: p.distance, faceCm: face, endsPlanned: ends,
                          arrowsPerEnd: ape, shots: shots, finished: true,
                          endDate: p.date.addingTimeInterval(p.duration ?? Double(shots.count) * 40))
        round.imported = !hasPositions
        return round
    }

    /// Where to draw an arrow so it scores `value`: at the file's position if there is one
    /// (moved in or out just enough to sit on the right ring, since other apps round line
    /// cutters differently), otherwise mid-ring, spread around the face.
    static func place(_ point: CSVRoundParser.Point?, value v: Int, isX: Bool, index i: Int) -> (Double, Double) {
        // Ring for score v (ScoringRules: score = 10 - Int(r * 10), X inside xRadius).
        let band: ClosedRange<Double> =
            v == 0 ? 1.02...1.15
            : isX ? 0...(ScoringRules.xRadius - 0.004)
            : v == 10 ? (ScoringRules.xRadius + 0.004)...0.096
            : (Double(10 - v) / 10 + 0.004)...(Double(11 - v) / 10 - 0.004)
        let angle: Double, r: Double
        if let point, point.x != 0 || point.y != 0 {
            angle = atan2(point.y, point.x)
            r = min(max((point.x * point.x + point.y * point.y).squareRoot(), band.lowerBound), band.upperBound)
        } else {
            angle = Double(i) * 2.39996   // golden angle keeps them spread out
            r = isX ? 0.025 : (band.lowerBound + band.upperBound) / 2
        }
        return (r * cos(angle), r * sin(angle))
    }
}
