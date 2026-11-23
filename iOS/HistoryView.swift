import SwiftUI
import SwiftData
import Charts

struct HistoryView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(AppRouter.self) private var router
    @Query(filter: #Predicate<Round> { $0.finished }, sort: \Round.startDate, order: .reverse)
    private var rounds: [Round]
    @State private var range: Range = .all
    @State private var distance = 18
    @State private var distanceFilter: Int?
    @State private var completeOnly = false

    enum Range: String, CaseIterable { case week = "Week", month = "Month", year = "Year", all = "All" }

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.historyPath) {
            // A plain List (styled like the cards) so sessions get native swipe-to-delete.
            List {
                Group {
                    TabHeader(title: "History")
                    Picker("Range", selection: $range) {
                        ForEach(Range.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.bottom, Layout.cardSpacing + 6)

                    if rounds.isEmpty {
                        ContentUnavailableView("No Rounds Yet", systemImage: "target",
                                               description: Text("Finished rounds show up here. Tap the profile button on Scoring to load sample data."))
                            .padding(.top, 60)
                    } else {
                        ScoreProgressCard(rounds: filtered, distances: distances, distance: $distance)
                            .padding(.bottom, Layout.sectionGap)
                        HStack {
                            Text("Sessions").font(.title2.bold())
                            Spacer()
                            filterMenu
                        }
                        .padding(.bottom, Layout.cardSpacing)
                        if sessions.isEmpty {
                            Text("No sessions match this filter.")
                                .foregroundStyle(Theme.secondaryText).padding(.vertical, 24)
                        }
                    }
                }
                .listRowInsets(EdgeInsets(top: 0, leading: Layout.margin, bottom: 0, trailing: Layout.margin))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)

                ForEach(sessions) { round in
                    SessionRow(round: round)
                        .contentShape(Rectangle())
                        .onTapGesture { router.historyPath.append(round) }
                        .listRowInsets(EdgeInsets(top: 0, leading: Layout.margin, bottom: Layout.cardSpacing, trailing: Layout.margin))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { delete(round) } label: { Label("Delete", systemImage: "trash.fill") }
                                .tint(Theme.red)
                        }
                }
                Color.clear.frame(height: 24)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Round.self) { RoundSummaryView(round: $0, accent: Theme.red) }
        }
    }

    private var filtered: [Round] {
        guard let days = [Range.week: 7, .month: 31, .year: 365][range] else { return rounds }
        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: .now)!
        return rounds.filter { $0.startDate >= cutoff }
    }

    private var distances: [Int] { Array(Set(rounds.map(\.distance))).sorted() }

    private func delete(_ round: Round) {
        let info = [(id: round.id, start: round.startDate, end: round.endDate)]
        Task { await WorkoutManager.shared.deleteWorkouts(for: info) }   // and its Apple Health workout
        withAnimation { ctx.delete(round) }
        try? ctx.save()
    }

    private var sessions: [Round] {
        filtered.filter { (distanceFilter == nil || $0.distance == distanceFilter) && (!completeOnly || $0.isComplete) }
    }

    private var filterActive: Bool { distanceFilter != nil || completeOnly }

    private var filterMenu: some View {
        Menu {
            Picker("Distance", selection: $distanceFilter) {
                Text("All Distances").tag(Int?.none)
                ForEach(distances, id: \.self) { Text("\($0) m").tag(Int?.some($0)) }
            }
            Toggle("Complete Rounds Only", isOn: $completeOnly)
            if filterActive {
                Button("Clear Filters", systemImage: "xmark.circle") { distanceFilter = nil; completeOnly = false }
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
        }
        .glassEffect(filterActive ? .regular.tint(Theme.red).interactive() : .regular.interactive(), in: Circle())
        .accessibilityLabel("Filter Sessions")
    }
}

/// RISE-style progression: each round is a dot, a smoothed trend line shows improvement.
struct ScoreProgressCard: View {
    let rounds: [Round]
    let distances: [Int]
    @Binding var distance: Int

    private var points: [Round] {
        rounds.filter { $0.distance == distance && $0.isComplete }.sorted { $0.startDate < $1.startDate }
    }

    private var trend: [(Date, Double)] {
        let s = points.map { Double($0.total) }
        return points.enumerated().map { i, r in
            let window = s[max(0, i - 2)...min(s.count - 1, i + 2)]
            return (r.startDate, window.reduce(0, +) / Double(window.count))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Score Progress").font(.headline)
                Spacer()
                ForEach(distances, id: \.self) { d in
                    Button("\(d) m") { distance = d }
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(d == distance ? Theme.red : .white.opacity(0.1)))
                        .buttonStyle(.plain)
                }
            }
            if points.count < 2 {
                Text("Shoot at least two complete \(distance) m rounds to see your progress.")
                    .foregroundStyle(Theme.secondaryText).padding(.vertical, 30)
            } else {
                headline
                chart.frame(height: 150)
            }
        }
        .padding(Layout.cardPadding)
        .background(RoundedRectangle(cornerRadius: Layout.cardRadius).fill(Theme.card)
            .overlay(RoundedRectangle(cornerRadius: Layout.cardRadius).fill(Theme.red.opacity(0.14))))
        .onAppear { if !distances.contains(distance), let first = distances.first { distance = first } }
    }

    private var headline: some View {
        let s = points.map { Double($0.total) }
        let n = min(3, s.count / 2)
        let first = s.prefix(n).reduce(0, +) / Double(max(1, n))
        let last = s.suffix(n).reduce(0, +) / Double(max(1, n))
        let delta = Int((last - first).rounded())
        let since = points.first!.startDate.formatted(.dateTime.month(.wide))
        return HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(delta >= 0 ? "+\(delta)" : "\(delta)").font(.system(size: 40, weight: .bold, design: .rounded))
                    Text("points").font(.system(size: 17, weight: .bold, design: .rounded)).opacity(0.8)
                }
                .foregroundStyle(Theme.red)
                Text("since \(since) · avg \(Int(first)) → \(Int(last))").font(.footnote).foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text("Best").font(.footnote).foregroundStyle(Theme.secondaryText)
                Text("\(points.map(\.total).max() ?? 0)").font(.system(size: 22, weight: .bold, design: .rounded))
            }
        }
    }

    private var chart: some View {
        let totals = points.map(\.total)
        let lo = Double((totals.min() ?? 0) - 6), hi = Double((totals.max() ?? 0) + 6)
        let best = totals.max()
        return Chart {
            ForEach(trend, id: \.0) { d, v in
                AreaMark(x: .value("Date", d), yStart: .value("Base", lo), yEnd: .value("Trend", v))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(LinearGradient(colors: [Theme.red.opacity(0.3), Theme.red.opacity(0)],
                                                    startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Date", d), y: .value("Trend", v))
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                    .foregroundStyle(Theme.red)
            }
            ForEach(points) { r in
                PointMark(x: .value("Date", r.startDate), y: .value("Score", r.total))
                    .foregroundStyle(r.total == best ? .white : Theme.red.opacity(0.6))
                    .symbolSize(r.total == best ? 70 : 35)
            }
        }
        .chartYScale(domain: lo...hi)
        .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) }
        .chartXAxis { AxisMarks(values: .stride(by: .month)) { AxisValueLabel(format: .dateTime.month(.abbreviated)) } }
    }
}

struct SessionRow: View {
    let round: Round

    var body: some View {
        HStack(spacing: 14) {
            MiniTarget(shots: round.imported ? [] : round.shots, color: Theme.red).frame(width: 60, height: 60)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(round.total)").font(.system(size: 28, weight: .bold, design: .rounded)).foregroundStyle(Theme.red)
                    Text("/\(round.maxScore)").font(.system(size: 17, weight: .bold, design: .rounded)).foregroundStyle(Theme.secondaryText)
                }
                Text(round.formatLine).font(.subheadline.weight(.semibold))
                Text("\(round.startDate.shortLabel) · Avg end \(String(format: "%.1f", round.avgEnd))")
                    .font(.footnote).foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            if !round.isComplete {
                ZStack {
                    ProgressRing(progress: Double(round.completedEnds) / Double(round.endsPlanned), color: Theme.red, lineWidth: 5)
                    Text("\(round.completedEnds)/\(round.endsPlanned)").font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.red)
                }
                .frame(width: 48, height: 48)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: Layout.cardRadius).fill(Theme.card)
            .overlay(RoundedRectangle(cornerRadius: Layout.cardRadius).fill(Theme.red.opacity(0.14))))
    }
}
