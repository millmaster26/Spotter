import Foundation
import SwiftData

/// Turns parsed CSV rows into rounds. Imported files usually have scores but not where
/// each arrow hit, so arrows are placed on the right ring for their score (scorecards and
/// totals are exact) and the round is marked `imported` so no plot is drawn for it.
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

        let shots = values.enumerated().map { i, v -> Shot in
            let isX = i < xs.count && xs[i]
            // Middle of the ring that scores `v` (ScoringRules: score = 10 - Int(r * 10)).
            let r = v == 0 ? 1.08 : (isX ? 0.025 : (Double(10 - v) + 0.5) / 10)
            let angle = Double(i) * 2.39996   // golden angle keeps them spread out
            return Shot(end: i / ape, x: r * cos(angle), y: r * sin(angle))
        }
        let face = p.faceCm ?? (p.distance <= 25 ? 40 : 122)
        let round = Round(startDate: p.date, distance: p.distance, faceCm: face, endsPlanned: ends,
                          arrowsPerEnd: ape, shots: shots, finished: true,
                          endDate: p.date.addingTimeInterval(Double(shots.count) * 40))
        round.imported = true
        return round
    }
}
