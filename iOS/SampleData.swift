import Foundation
import SwiftData

/// Test helpers reachable from the profile menu.
enum SampleData {
    @MainActor
    static func load(into ctx: ModelContext) {
        let cal = Calendar.current
        let now = Date.now
        // 14 rounds at 18 m over ~8 weeks, steadily tightening groups.
        var eighteens: [Round] = []
        var seventy: Round?
        for i in 0..<14 {
            let t = Double(i) / 13
            let spread = 0.22 - 0.075 * t + Double.random(in: -0.015...0.015)
            let date = cal.date(byAdding: .day, value: -56 + i * 4, to: now)!
            let r = makeRound(distance: 18, face: 40, ends: 10, arrows: 3, spread: spread, date: date)
            ctx.insert(r)
            eighteens.append(r)
        }
        for (i, d) in [-20, -11, -3].enumerated() {
            let date = cal.date(byAdding: .day, value: d, to: now)!
            let r = makeRound(distance: i == 1 ? 70 : 50, face: 122, ends: 12, arrows: 6, spread: 0.3, date: date,
                              stopAfter: i == 1 ? 9 : nil)
            ctx.insert(r)
            if i == 1 { seventy = r }
        }
        for (d, v) in [(18, 4.2), (50, 6.4), (70, 8.1)] where SightMark.value(for: d, in: ctx) == nil {
            ctx.insert(SightMark(distance: d, value: v))
        }
        let marks: [Int: Double] = [18: 4.2, 50: 6.4, 70: 8.1]
        for r in eighteens + [seventy].compactMap({ $0 }) { r.sightMark = marks[r.distance] }
        let notes: [(String, String, Bool, String?, Int)] = [
            ("Sight marks", "18 m 4.2 · 70 m 8.1\n50 m 6.4", true, nil, -2),
            ("Form checklist", "Relax bow hand, hold at anchor, follow through", true, nil, -4),
            ("Left drift at 70 m", "Wind from the right. Every arrow landed left of centre once it picked up. Aim off one ring right next end.", false, "70 m · End 4", 0),
            ("Spotter", "", false, nil, 0),
            ("Best group yet", "Anchor felt solid", false, "18 m · End 7", -9),
        ]
        for n in notes {
            let date = cal.date(byAdding: .day, value: n.4, to: now)!
            // Linked notes point at a real round and end so the link card can open it.
            let linked: (Round, Int)? = n.3.flatMap { label in
                label.hasPrefix("70") ? seventy.map { ($0, 3) } : eighteens.dropLast(2).last.map { ($0, 6) }
            }
            ctx.insert(Note(title: n.0, body: n.1, created: date, pinned: n.2,
                            roundID: linked?.0.id, endIndex: linked?.1, linkLabel: n.3))
        }
        try? ctx.save()
        SyncManager.shared.pushContextToWatch()
    }

    @MainActor
    static func erase(_ ctx: ModelContext) {
        let rounds = (try? ctx.fetch(FetchDescriptor<Round>())) ?? []
        let info = rounds.map { (id: $0.id, start: $0.startDate, end: $0.endDate) }
        Task { await WorkoutManager.shared.deleteWorkouts(for: info) }
        try? ctx.delete(model: Round.self)
        try? ctx.delete(model: Note.self)
        try? ctx.delete(model: SightMark.self)
        try? ctx.save()
        SyncManager.shared.pushContextToWatch()
    }

    private static func makeRound(distance: Int, face: Int, ends: Int, arrows: Int, spread: Double,
                                  date: Date, stopAfter: Int? = nil) -> Round {
        let shotEnds = stopAfter ?? ends
        var shots: [Shot] = []
        for e in 0..<shotEnds {
            for _ in 0..<arrows {
                let (gx, gy) = gaussian()
                shots.append(Shot(end: e, x: gx * spread + 0.02, y: gy * spread + 0.03))
            }
        }
        let r = Round(startDate: date, distance: distance, faceCm: face, endsPlanned: ends, arrowsPerEnd: arrows,
                      shots: shots, finished: true,
                      endDate: date.addingTimeInterval(Double(shotEnds) * 240 + 600))
        return r
    }

    private static func gaussian() -> (Double, Double) {
        let u1 = Double.random(in: 0.0001..<1), u2 = Double.random(in: 0..<1)
        let m = (-2 * log(u1)).squareRoot()
        return (m * cos(2 * .pi * u2), m * sin(2 * .pi * u2))
    }
}
