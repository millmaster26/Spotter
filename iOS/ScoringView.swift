import SwiftUI
import SwiftData

struct ScoringView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(AppRouter.self) private var router
    @Query(sort: \Favorite.order) private var favorites: [Favorite]
    @Query private var sightMarks: [SightMark]
    @State private var showNewRound = false
    @State private var editing: Favorite?
    @State private var pendingStart: Round?
    @State private var activeRound: Round?

    var body: some View {
        NavigationStack {
            List {
                TabHeader(title: "Scoring")
                    .listRowInsets(EdgeInsets(top: 0, leading: Layout.margin, bottom: 0, trailing: Layout.margin))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                ForEach(favorites) { fav in
                    FavoriteCard(favorite: fav, sightMark: sightMarks.first { $0.distance == fav.distance }?.value) { start(fav) }
                        .listRowInsets(EdgeInsets(top: 0, leading: Layout.margin, bottom: Layout.cardSpacing, trailing: Layout.margin))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { delete(fav) } label: { Label("Delete", systemImage: "trash.fill") }
                                .tint(Theme.red)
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
                .listRowInsets(EdgeInsets(top: 0, leading: Layout.margin, bottom: Layout.cardSpacing, trailing: Layout.margin))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showNewRound, onDismiss: launchPending) {
                NewRoundSheet { round in pendingStart = round }
            }
            .sheet(item: $editing) { fav in NewRoundSheet(editing: fav) }
            .fullScreenCover(item: $activeRound) { round in RoundFlowView(round: round) }
            .onChange(of: router.quickStart) { handleQuickStart() }
            .onAppear(perform: handleQuickStart)   // cold launch from the widget
        }
    }

    private func start(_ fav: Favorite) {
        let round = Round(distance: fav.distance, faceCm: fav.faceCm, endsPlanned: fav.ends, arrowsPerEnd: fav.arrowsPerEnd)
        ctx.insert(round)
        activeRound = round
    }

    /// Widget tap: start that distance straight away (using your favourite's ends/arrows
    /// when you have one), or open New Round for Custom.
    private func handleQuickStart() {
        guard let preset = router.quickStart else { return }
        router.quickStart = nil
        guard activeRound == nil else { return }
        guard let d = preset.distance else { showNewRound = true; return }
        if let fav = favorites.first(where: { $0.distance == d }) {
            start(fav)
        } else {
            let round = Round(distance: d, faceCm: preset.face, endsPlanned: preset.ends, arrowsPerEnd: preset.arrows)
            ctx.insert(round)
            activeRound = round
        }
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
    var sightMark: Double? = nil
    var onPlay: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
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
            // Fitness "Workout Details" grid: two equal columns, white label over a
            // bold value in the tab color, units in small caps.
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                GridRow {
                    stat("Ends", "\(favorite.ends)")
                    stat("Arrows per End", "\(favorite.arrowsPerEnd)")
                }
                GridRow {
                    stat("Sight", sightMark.map(SightMark.format) ?? "–")
                    stat("Target Face", "\(favorite.faceCm)", unit: "CM")
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: Layout.cardRadius).fill(Theme.card)
                .overlay(RoundedRectangle(cornerRadius: Layout.cardRadius).fill(Theme.yellow.opacity(0.13)))
        )
    }

    private func stat(_ label: String, _ value: String, unit: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.8)
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(value).font(.system(.title2, design: .rounded).weight(.semibold).monospacedDigit())
                if let unit {
                    Text(unit).font(.system(.subheadline, design: .rounded).weight(.bold))
                }
            }
            .foregroundStyle(Theme.yellow)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}


/// "⌖ 8.1" — the sight mark for a distance.
struct SightMarkBadge: View {
    var value: Double
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "scope").font(.subheadline.weight(.semibold))
            Text("Sight \(SightMark.format(value))")
        }
        .font(.system(.subheadline, design: .rounded).weight(.bold))
        .foregroundStyle(Theme.yellow)
        .padding(.horizontal, 11).padding(.vertical, 7)
        .background(Capsule().fill(Theme.yellow.opacity(0.16)))
            .accessibilityLabel("Sight mark \(SightMark.format(value))")
    }
}
