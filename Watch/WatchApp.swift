import SwiftUI
import SwiftData
import HealthKit
import WatchKit

/// Woken by the iPhone (HKHealthStore.startWatchApp) to record the workout for a round
/// being scored on the phone, so heart rate comes from the wrist.
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { @MainActor in
            WorkoutManager.shared.companionMode = true
            await WorkoutManager.shared.start(configuration: workoutConfiguration)
        }
    }
}

@main
struct ArcheryWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var appDelegate
    let container: ModelContainer

    init() {
        container = AppStore.makeContainer()
        SyncManager.shared.activate(container: container)
    }

    var body: some Scene {
        WindowGroup { WatchHomeView() }
        .modelContainer(container)
    }
}

/// Landing page: a copy of the iPhone Scoring tab.
struct WatchHomeView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Favorite.order) private var favorites: [Favorite]
    @Query private var sightMarks: [SightMark]
    @State private var active: Round?
    @State private var showNew = false
    private var workout = WorkoutManager.shared

    var body: some View {
        // The round replaces the home screen instead of being a full-screen cover,
        // so there's no system close button on top of the round's own controls.
        if let active {
            WatchRoundView(round: active, onClose: { self.active = nil }).id(active.id)
        } else if workout.companionMode {
            WatchCompanionWorkoutView()
        } else {
            home
        }
    }

    private var home: some View {
        NavigationStack {
            List {
                ForEach(favorites) { fav in
                    Button { start(distance: fav.distance, face: fav.faceCm, ends: fav.ends, arrows: fav.arrowsPerEnd) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 0) {
                                Text("\(fav.distance) m").font(.system(size: 20, weight: .bold, design: .rounded))
                                HStack(spacing: 6) {
                                    Text("\(fav.ends) × \(fav.arrowsPerEnd)").foregroundStyle(Theme.secondaryText)
                                    if let mark = sightMarks.first(where: { $0.distance == fav.distance }) {
                                        Label(SightMark.format(mark.value), systemImage: "scope")
                                            .labelStyle(.titleAndIcon)
                                            .foregroundStyle(Theme.yellow)
                                    }
                                }
                                .font(.footnote)
                            }
                            Spacer()
                            Image(systemName: "play.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(.black)
                                .frame(width: 32, height: 32).background(Circle().fill(Theme.yellow))
                        }
                    }
                    .listRowBackground(RoundedRectangle(cornerRadius: 16).fill(Theme.yellow.opacity(0.16)))
                }
                Button { showNew = true } label: {
                    Label("New Round", systemImage: "plus").font(.headline).foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                }
                .listRowBackground(Capsule().fill(Theme.yellow))
            }
            .navigationTitle { Text("Scoring").foregroundStyle(Theme.yellow) }
            .sheet(isPresented: $showNew) {
                WatchNewRoundView { d, f, e, a in showNew = false; start(distance: d, face: f, ends: e, arrows: a) }
            }
        }
    }

    private func start(distance: Int, face: Int, ends: Int, arrows: Int) {
        let r = Round(distance: distance, faceCm: face, endsPlanned: ends, arrowsPerEnd: arrows)
        ctx.insert(r)
        active = r
    }
}

struct WatchNewRoundView: View {
    var onStart: (Int, Int, Int, Int) -> Void
    @State private var distance = 18
    @State private var ends = 10
    @State private var arrows = 3

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Stepper("\(distance) m", value: $distance, in: 5...90, step: 5)
                Stepper("\(ends) ends", value: $ends, in: 1...36)
                Stepper("\(arrows) arrows", value: $arrows, in: 1...6)
                Button("Start") { onStart(distance, distance <= 25 ? 40 : 122, ends, arrows) }
                    .tint(Theme.yellow)
                    .buttonStyle(.borderedProminent)
            }
        }
        .navigationTitle("New Round")
    }
}

/// Shown while the iPhone is scoring and the Watch records the workout.
struct WatchCompanionWorkoutView: View {
    private var workout = WorkoutManager.shared

    var body: some View {
        VStack(spacing: 6) {
            Label("Scoring on iPhone", systemImage: "iphone").font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.yellow)
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Text((workout.startDate.map { Date.now.timeIntervalSince($0) } ?? 0).clock)
                    .font(.system(size: 36, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Theme.yellow)
            }
            HStack(spacing: 14) {
                HeartRateLabel(bpm: workout.heartRate)
                Text("\(Int(workout.activeCalories)) kcal").font(.system(.headline, design: .rounded))
            }
            Button("End Workout") {
                Task { await workout.end(metadata: [:], save: true) }
            }
            .tint(Theme.red)
            .padding(.top, 4)
        }
    }
}

struct HeartRateLabel: View {
    var bpm: Double?
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "heart.fill").foregroundStyle(Theme.red)
                .symbolEffect(.pulse, isActive: bpm != nil)
            Text(bpm.map { "\(Int($0))" } ?? "--").font(.system(.headline, design: .rounded).monospacedDigit())
        }
    }
}
