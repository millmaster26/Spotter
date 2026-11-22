import SwiftUI
import SwiftData

struct ScoringView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Favorite.order) private var favorites: [Favorite]
    @State private var showNewRound = false
    @State private var editing: Favorite?
    @State private var pendingStart: Round?
    @State private var activeRound: Round?

    var body: some View {
        NavigationStack {
            List {
                ForEach(favorites) { fav in
                    FavoriteCard(favorite: fav) { start(fav) }
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { delete(fav) } label: { Label("Delete", systemImage: "trash.fill") }
                            Button { editing = fav } label: { Label("Edit", systemImage: "pencil") }.tint(.gray)
                        }
                }
                Button { showNewRound = true } label: {
                    Label("New Round", systemImage: "plus")
                        .font(.headline)
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Capsule().fill(Theme.yellow))
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .navigationTitle("Scoring")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { ProfileMenu() }
            }
            .sheet(isPresented: $showNewRound, onDismiss: launchPending) {
                NewRoundSheet { round in pendingStart = round }
            }
            .sheet(item: $editing) { fav in NewRoundSheet(editing: fav) }
            .fullScreenCover(item: $activeRound) { round in RoundFlowView(round: round) }
        }
    }

    private func start(_ fav: Favorite) {
        let round = Round(distance: fav.distance, faceCm: fav.faceCm, endsPlanned: fav.ends, arrowsPerEnd: fav.arrowsPerEnd)
        ctx.insert(round)
        activeRound = round
    }

    private func launchPending() {
        if let r = pendingStart { activeRound = r; pendingStart = nil }
    }

    private func delete(_ fav: Favorite) {
        ctx.delete(fav)
        try? ctx.save()
        SyncManager.shared.pushContextToWatch()
    }
}

struct FavoriteCard: View {
    let favorite: Favorite
    var onPlay: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(favorite.distance)").font(.system(size: 36, weight: .bold, design: .rounded))
                    Text("m").font(.system(size: 22, weight: .bold, design: .rounded)).opacity(0.85)
                }
                Spacer()
                Button(action: onPlay) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Theme.yellow))
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 8) {
                chip("\(favorite.ends) ends")
                chip("\(favorite.arrowsPerEnd) arrows / end")
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 24).fill(Theme.card)
                .overlay(RoundedRectangle(cornerRadius: 24).fill(Theme.yellow.opacity(0.13)))
        )
    }

    private func chip(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white.opacity(0.85))
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.yellow.opacity(0.12)))
    }
}

/// Profile menu. Includes test helpers so the History and Notes tabs have something to show.
struct ProfileMenu: View {
    @Environment(\.modelContext) private var ctx

    var body: some View {
        Menu {
            Button("Load Sample Data", systemImage: "wand.and.stars") { SampleData.load(into: ctx) }
            Button("Erase All Rounds & Notes", systemImage: "trash", role: .destructive) { SampleData.erase(ctx) }
        } label: {
            Image(systemName: "person.fill")
        }
    }
}
