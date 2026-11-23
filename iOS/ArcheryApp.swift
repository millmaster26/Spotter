import SwiftUI
import SwiftData

@main
struct ArcheryApp: App {
    let container: ModelContainer

    init() {
        container = AppStore.makeContainer()
        SyncManager.shared.activate(container: container)
        // Tidy up Health workouts whose rounds were deleted.
        let ctx = container.mainContext
        Task { @MainActor in await WorkoutManager.shared.removeOrphanedWorkouts(in: ctx) }
        #if DEBUG
        // Simulator only: saves one sample Archery workout so Fitness has something to show.
        if ProcessInfo.processInfo.arguments.contains("-seedHealthWorkout") {
            Task { @MainActor in await DebugHealthSeed.run(in: ctx) }
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)
        }
        .modelContainer(container)
    }
}

enum AppTab: Hashable { case scoring, history, notes }

/// Cross-tab navigation: lets a note's linked end open that round in History,
/// and presents Profile from the root.
@Observable final class AppRouter {
    var tab: AppTab = .scoring
    var historyPath: [Round] = []
    var showProfile = false
    /// Set by the Start Round widget; ScoringView starts it.
    var quickStart: RoundPreset?

    func open(_ round: Round) {
        historyPath = [round]
        tab = .history
    }
}

struct RootView: View {
    @State private var router = AppRouter()

    var body: some View {
        TabView(selection: Binding(get: { router.tab }, set: { router.tab = $0 })) {
            Tab("Scoring", systemImage: "target", value: .scoring) { ScoringView() }
            Tab("History", systemImage: "calendar", value: .history) { HistoryView() }
            Tab("Notes", systemImage: "list.bullet.clipboard", value: .notes) { NotesView() }
        }
        .tint(tint)
        // Presented here, not from the header button, so the sheet doesn't inherit list-row styling.
        .sheet(isPresented: Binding(get: { router.showProfile }, set: { router.showProfile = $0 })) { ProfileView() }
        .environment(router)
        .onOpenURL { url in
            guard let preset = RoundPreset(url: url) else { return }
            router.showProfile = false
            router.tab = .scoring
            router.quickStart = preset
        }
    }

    private var tint: Color {
        switch router.tab {
        case .scoring: Theme.yellow
        case .history: Theme.red
        case .notes: Theme.blue
        }
    }
}

/// Round glass icon button used in toolbars and over the target.
struct GlassIconButton: View {
    var systemName: String
    var tint: Color = .white
    var size: CGFloat = 44
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * 0.43, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Circle())
    }
}
