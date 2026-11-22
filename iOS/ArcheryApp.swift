import SwiftUI
import SwiftData

@main
struct ArcheryApp: App {
    let container: ModelContainer

    init() {
        container = AppStore.makeContainer()
        SyncManager.shared.activate(container: container)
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

struct RootView: View {
    @State private var tab: AppTab = .scoring

    var body: some View {
        TabView(selection: $tab) {
            Tab("Scoring", systemImage: "target", value: .scoring) { ScoringView() }
            Tab("History", systemImage: "calendar", value: .history) { HistoryView() }
            Tab("Notes", systemImage: "list.bullet.clipboard", value: .notes) { NotesView() }
        }
        .tint(tint)
    }

    private var tint: Color {
        switch tab {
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
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Circle())
    }
}
