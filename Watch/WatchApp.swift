import SwiftUI
import SwiftData

@main
struct ArcheryWatchApp: App {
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
    @State private var active: Round?
    @State private var showNew = false

    var body: some View {
        NavigationStack {
            List {
                ForEach(favorites) { fav in
                    Button { start(distance: fav.distance, face: fav.faceCm, ends: fav.ends, arrows: fav.arrowsPerEnd) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 0) {
                                Text("\(fav.distance) m").font(.system(size: 20, weight: .bold, design: .rounded))
                                Text("\(fav.ends) × \(fav.arrowsPerEnd)").font(.footnote).foregroundStyle(Theme.secondaryText)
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
            .fullScreenCover(item: $active) { WatchRoundView(round: $0) }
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
