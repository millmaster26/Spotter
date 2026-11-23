import Foundation
import SwiftData

enum DataTools {
    /// Erase All Rounds & Notes: also removes the rounds' Apple Health workouts.
    @MainActor
    static func erase(_ ctx: ModelContext) {
        let rounds = (try? ctx.fetch(FetchDescriptor<Round>())) ?? []
        let info = rounds.map { (id: $0.id, start: $0.startDate, end: $0.endDate) }
        Task { await WorkoutManager.shared.deleteWorkouts(for: info) }
        try? ctx.delete(model: Round.self)
        try? ctx.delete(model: Note.self)
        try? ctx.save()
        SyncManager.shared.pushContextToWatch()
    }
}
