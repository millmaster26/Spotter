import Foundation
import HealthKit
import Observation

/// Records each round as an Apple Health **Archery** workout, with live heart rate and
/// active energy, the way lifting apps log a session.
///
/// - Watch rounds run the workout on the Watch.
/// - iPhone rounds launch the Watch app to record it there when a Watch is paired
///   (so heart rate comes from your wrist); otherwise the iPhone runs the workout itself.
@MainActor @Observable
final class WorkoutManager: NSObject {
    static let shared = WorkoutManager()

    @ObservationIgnored let store = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    @ObservationIgnored private var lastRelay = Date.distantPast

    var heartRate: Double?
    var activeCalories: Double = 0
    var isActive = false
    var isPaused = false
    var startDate: Date?

    #if os(iOS)
    /// This phone round's workout is being recorded on the Watch.
    var recordingOnWatch = false
    #endif
    #if os(watchOS)
    /// The Watch is recording a workout for a round being scored on the iPhone.
    var companionMode = false
    #endif

    static let enabledKey = "health.enabled"
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    static var available: Bool { HKHealthStore.isHealthDataAvailable() }

    private var shareTypes: Set<HKSampleType> {
        [HKObjectType.workoutType(), HKQuantityType(.activeEnergyBurned), HKQuantityType(.heartRate)]
    }
    private var readTypes: Set<HKObjectType> {
        [HKObjectType.workoutType(), HKQuantityType(.activeEnergyBurned), HKQuantityType(.heartRate)]
    }

    @discardableResult
    func requestAuthorization() async -> Bool {
        guard Self.available else { return false }
        do { try await store.requestAuthorization(toShare: shareTypes, read: readTypes); return true }
        catch { return false }
    }

    static func configuration(distance: Int) -> HKWorkoutConfiguration {
        let c = HKWorkoutConfiguration()
        c.activityType = .archery
        c.locationType = distance <= 25 ? .indoor : .outdoor
        return c
    }

    func start(configuration: HKWorkoutConfiguration) async {
        guard Self.enabled, Self.available, session == nil else { return }
        await requestAuthorization()
        do {
            let session = try HKWorkoutSession(healthStore: store, configuration: configuration)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: configuration)
            session.delegate = self
            builder.delegate = self
            self.session = session
            self.builder = builder
            let start = Date()
            session.startActivity(with: start)
            try await builder.beginCollection(at: start)
            startDate = start
            isActive = true
            isPaused = false
        } catch {
            session = nil
            builder = nil
        }
    }

    func pause() { session?.pause() }
    func resume() { session?.resume() }

    /// Ends the workout. Saves it to Health with the round's score, or throws it away
    /// when the round was abandoned before any arrows were shot.
    func end(metadata: [String: Any], save: Bool) async {
        guard let session, let builder else { return }
        session.end()
        do {
            try await builder.endCollection(at: .now)
            if save {
                try await builder.addMetadata(metadata)
                _ = try await builder.finishWorkout()
            } else {
                builder.discardWorkout()
            }
        } catch {}
        self.session = nil
        self.builder = nil
        reset()
    }

    func reset() {
        isActive = false
        isPaused = false
        heartRate = nil
        activeCalories = 0
        startDate = nil
        #if os(iOS)
        recordingOnWatch = false
        #endif
        #if os(watchOS)
        companionMode = false
        #endif
    }

    /// Score details stored on the workout; the indoor flag drives Fitness's label.
    static func metadata(for round: Round) -> [String: Any] {
        [HKMetadataKeyIndoorWorkout: round.distance <= 25,
         HKMetadataKeyWorkoutBrandName: brand,
         "ArcheryDistanceMeters": round.distance,
         "ArcheryScore": round.total,
         "ArcheryMaxScore": round.maxScore,
         "ArcheryArrows": round.shots.count,
         "ArcheryEnds": round.completedEnds,
         roundIDKey: round.id.uuidString]
    }

    /// Links a Health workout back to the round it was recorded for.
    static let roundIDKey = "ArcheryRoundID"
    static let brand = "Archery Scoring"

    fileprivate func update(heartRate hr: Double?, calories: Double?) {
        if let hr { heartRate = hr }
        if let calories { activeCalories = calories }
        #if os(watchOS)
        // Keep the phone's live screen showing your heart rate.
        if companionMode, let hr, Date.now.timeIntervalSince(lastRelay) > 4 {
            lastRelay = .now
            SyncManager.shared.sendHeartRate(hr)
        }
        #endif
    }
}

extension WorkoutManager: HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        Task { @MainActor in self.isPaused = toState == .paused }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {}

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let hr = workoutBuilder.statistics(for: HKQuantityType(.heartRate))?
            .mostRecentQuantity()?.doubleValue(for: .count().unitDivided(by: .minute()))
        let kcal = workoutBuilder.statistics(for: HKQuantityType(.activeEnergyBurned))?
            .sumQuantity()?.doubleValue(for: .kilocalorie())
        Task { @MainActor in self.update(heartRate: hr, calories: kcal) }
    }
}

#if os(iOS)
import SwiftData

/// Keeps Apple Health in step with History: deleting a round deletes its workout.
extension WorkoutManager {
    /// Archery workouts this app saved to Health, newest first.
    private func ownWorkouts(predicate extra: NSPredicate? = nil) async -> [HKWorkout] {
        var parts: [NSPredicate] = [HKQuery.predicateForObjects(from: HKSource.default()),
                                    HKQuery.predicateForWorkouts(with: .archery)]
        if let extra { parts.append(extra) }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(NSCompoundPredicate(andPredicateWithSubpredicates: parts))],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)])
        return (try? await descriptor.result(for: store)) ?? []
    }

    /// Deletes the Health workout for these rounds (matched by round ID, or for workouts
    /// saved before IDs were added, by start time).
    func deleteWorkouts(for rounds: [(id: UUID, start: Date, end: Date?)]) async {
        guard Self.available, !rounds.isEmpty else { return }
        let workouts = await ownWorkouts()
        let ids = Set(rounds.map { $0.id.uuidString })
        let doomed = workouts.filter { w in
            if let id = w.metadata?[Self.roundIDKey] as? String { return ids.contains(id) }
            return rounds.contains { r in
                w.startDate >= r.start.addingTimeInterval(-120) && w.startDate <= (r.end ?? r.start).addingTimeInterval(120)
            }
        }
        guard !doomed.isEmpty else { return }
        try? await store.delete(doomed)
    }

    /// Removes Archery workouts this app saved whose round no longer exists (deleted
    /// before deletes reached Health). Only touches this iPhone app's own workouts.
    func removeOrphanedWorkouts(in ctx: ModelContext) async {
        guard Self.available else { return }
        let rounds = (try? ctx.fetch(FetchDescriptor<Round>())) ?? []
        let ids = Set(rounds.map { $0.id.uuidString })
        let workouts = await ownWorkouts()
        let orphans = workouts.filter { w in
            guard w.metadata?[HKMetadataKeyWorkoutBrandName] as? String == Self.brand else { return false }
            if let id = w.metadata?[Self.roundIDKey] as? String { return !ids.contains(id) }
            return !rounds.contains { abs($0.startDate.timeIntervalSince(w.startDate)) < 120
                || (w.startDate >= $0.startDate && w.startDate <= ($0.endDate ?? $0.startDate)) }
        }
        guard !orphans.isEmpty else { return }
        try? await store.delete(orphans)
    }
}
#endif
