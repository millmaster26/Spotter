#if DEBUG
import Foundation
import HealthKit
import SwiftData

/// Simulator helper: saves a finished round plus a matching Archery workout with
/// heart rate and energy, so Fitness's workout screens can be inspected.
enum DebugHealthSeed {
    @MainActor
    static func run(in ctx: ModelContext) async {
        let w = WorkoutManager.shared
        guard await w.requestAuthorization() else { return }
        let start = Date.now.addingTimeInterval(-3600)
        let end = start.addingTimeInterval(32 * 60)
        let round = CSVImport.makeRound(.init(date: start, distance: 18, faceCm: 40, ends: 10, arrowsPerEnd: 3,
                                              total: 271, xCount: 9, arrows: [], xs: []))
        round.imported = false
        round.endDate = end
        ctx.insert(round); try? ctx.save()

        let config = WorkoutManager.configuration(distance: 18)
        let builder = HKWorkoutBuilder(healthStore: w.store, configuration: config, device: .local())
        do {
            try await builder.beginCollection(at: start)
            var samples: [HKSample] = []
            for i in 0..<32 {
                let t = start.addingTimeInterval(Double(i) * 60)
                samples.append(HKQuantitySample(type: HKQuantityType(.heartRate),
                    quantity: HKQuantity(unit: .count().unitDivided(by: .minute()), doubleValue: Double(92 + (i * 7) % 23)),
                    start: t, end: t.addingTimeInterval(1)))
            }
            samples.append(HKQuantitySample(type: HKQuantityType(.activeEnergyBurned),
                quantity: HKQuantity(unit: .kilocalorie(), doubleValue: 118), start: start, end: end))
            try await builder.addSamples(samples)
            try await builder.addMetadata(WorkoutManager.metadata(for: round))
            try await builder.endCollection(at: end)
            _ = try await builder.finishWorkout()
        } catch {
            print("DebugHealthSeed failed: \(error)")
        }
    }
}
#endif
