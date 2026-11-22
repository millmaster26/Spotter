import Foundation
import Observation

/// Live state for a round being shot. Arrows for the current end stay pending
/// until the archer submits the end.
@Observable
final class ScoringSession {
    let round: Round
    var pending: [Shot] = []
    var currentEnd: Int

    init(round: Round) {
        self.round = round
        self.currentEnd = round.completedEnds
    }

    var arrowsPerEnd: Int { round.arrowsPerEnd }
    var endIsFull: Bool { pending.count >= arrowsPerEnd }
    var allShots: [Shot] { round.shots + pending }
    var runningTotal: Int { round.total + pending.reduce(0) { $0 + $1.score } }
    var pendingTotal: Int { pending.reduce(0) { $0 + $1.score } }
    /// Arrow cells are shown highest first, like a paper scorecard.
    var pendingSorted: [Shot] { pending.sorted { ($0.score, $0.isX ? 1 : 0) > ($1.score, $1.isX ? 1 : 0) } }
    var isLastEnd: Bool { currentEnd >= round.endsPlanned - 1 }
    var endLabel: String { "End \(min(currentEnd + 1, round.endsPlanned)) of \(round.endsPlanned)" }

    func place(x: Double, y: Double) {
        guard !endIsFull else { return }
        pending.append(Shot(end: currentEnd, x: x, y: y))
    }

    func undo() {
        if !pending.isEmpty { pending.removeLast() }
    }

    /// Returns true when the round is complete.
    @discardableResult
    func submitEnd() -> Bool {
        guard endIsFull else { return false }
        round.shots.append(contentsOf: pending)
        pending = []
        currentEnd += 1
        if round.isComplete { finish(); return true }
        return false
    }

    func finish() {
        round.shots.append(contentsOf: pending)
        pending = []
        round.finished = true
        round.endDate = .now
    }
}
