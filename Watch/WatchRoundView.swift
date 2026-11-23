import SwiftUI
import SwiftData
import WatchKit

/// 3-2-1 countdown, then vertical pages while shooting: Plot, Scorecard, Notes.
/// The ✕ in the corner (like the iPhone) opens Pause / End.
struct WatchRoundView: View {
    let round: Round
    var onClose: () -> Void
    @Environment(\.modelContext) private var ctx
    @State private var session: ScoringSession
    @State private var page = 0
    @State private var counting = true
    @State private var showControls = false
    @State private var finished = false
    @State private var calories: Double = 0

    init(round: Round, onClose: @escaping () -> Void) {
        self.round = round
        self.onClose = onClose
        _session = State(initialValue: ScoringSession(round: round))
    }

    var body: some View {
        content
            .onAppear {
                if round.sightMark == nil { round.sightMark = SightMark.value(for: round.distance, in: ctx) }
            }
    }

    @ViewBuilder private var content: some View {
        if finished {
            WatchRoundSummaryView(round: round, calories: calories, onDone: onClose)
                .transition(.opacity)
        } else if counting {
            WatchCountdownView(title: round.title) {
                withAnimation(.easeOut(duration: 0.3)) { counting = false }
                // Archery workout in Apple Health, with heart rate, starts with the first end.
                Task { await WorkoutManager.shared.start(configuration: WorkoutManager.configuration(distance: round.distance)) }
            }
        } else {
            // One NavigationStack around all pages: a stack nested inside a vertical page
            // crashes watchOS (UINavigationBar layout assertion) when you scroll to Notes.
            NavigationStack {
                TabView(selection: $page) {
                    WatchPlotView(session: session, onEndFull: submitEnd, onScorecard: { page = 1 }).tag(0)
                    WatchScorecardView(session: session).tag(1)
                    WatchNotesView(session: session).tag(2)
                }
                .tabViewStyle(.verticalPage)
                .animation(.default, value: page)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { withAnimation { showControls = true } } label: {
                            Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                        }
                        .accessibilityLabel("Pause or End")
                    }
                }
            }
            // "End n" centred in the top row, between the ✕ and the clock (watchOS has no
            // centred toolbar slot).
            .overlay(alignment: .top) {
                if page == 0 && !showControls {
                    VStack(spacing: 0) {
                        Text("End \(min(session.currentEnd + 1, round.endsPlanned))")
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(Theme.yellow)
                        if let mark = round.sightMark {
                            Label(SightMark.format(mark), systemImage: "scope")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                        .padding(.top, 26)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                if showControls {
                    WatchControlsOverlay(session: session,
                                         onResume: { withAnimation { showControls = false } },
                                         onEnd: { showControls = false; finish() })
                        .transition(.opacity)
                }
            }
        }
    }

    private func submitEnd() {
        Task {
            try? await Task.sleep(for: .milliseconds(900))
            guard session.endIsFull else { return }
            WKInterfaceDevice.current().play(.success)
            if session.submitEnd() { finish() } else { try? ctx.save() }
        }
    }

    private func finish() {
        if round.shots.isEmpty && session.pending.isEmpty {
            Task { await WorkoutManager.shared.end(metadata: [:], save: false) }
            ctx.delete(round); try? ctx.save(); onClose(); return
        }
        session.finish()
        try? ctx.save()
        SyncManager.shared.send(round: round)
        calories = WorkoutManager.shared.activeCalories
        let meta = WorkoutManager.metadata(for: round)
        Task { await WorkoutManager.shared.end(metadata: meta, save: true) }
        WKInterfaceDevice.current().play(.success)
        withAnimation(.easeOut(duration: 0.3)) { showControls = false; finished = true }
    }
}

struct WatchPlotView: View {
    let session: ScoringSession
    var onEndFull: () -> Void
    var onScorecard: () -> Void = {}
    @State private var touch: CGPoint?

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geo in
                let g = TargetGeometry(size: geo.size, zoom: 1, focus: .zero)
                let d = g.baseRadius * 2 * 1.08
                ZStack {
                    TargetFace(shots: session.allShots, currentEnd: session.currentEnd, dotSize: 5)
                    // Only the target itself takes plotting touches, so swipes that start
                    // outside it still page between screens.
                    Circle().fill(.clear)
                        .frame(width: d, height: d)
                        .contentShape(Circle())
                        .position(g.center)
                        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("target"))
                            .onChanged { v in if !session.endIsFull { touch = v.location } }
                            .onEnded { v in
                                defer { touch = nil }
                                guard !session.endIsFull else { return }
                                let p = g.normalized(v.location)
                                guard (p.x * p.x + p.y * p.y).squareRoot() < 1.3 else { return }
                                session.place(x: p.x, y: p.y)
                                WKInterfaceDevice.current().play(.click)
                                if session.endIsFull { onEndFull() }
                            })
                    if let t = touch { lens(at: t, g: g) }
                }
                .coordinateSpace(.named("target"))
            }
            Button(action: onScorecard) {
                HStack(spacing: session.arrowsPerEnd > 4 ? 3 : 5) {
                    let s = session.pendingSorted
                    ForEach(0..<session.arrowsPerEnd, id: \.self) { i in
                        ArrowCell(shot: i < s.count ? s[i] : nil, isNext: i == s.count, height: 24, corner: 7,
                                  font: .system(size: session.arrowsPerEnd > 4 ? 12 : 14, weight: .bold, design: .rounded))
                            .frame(maxWidth: 32)
                    }
                }
                .padding(.horizontal, 22)
            }
            .buttonStyle(.plain)
            .padding(.bottom, 6)
        }
        .ignoresSafeArea(edges: .bottom)

    }

    /// Liquid Glass loupe above the finger: the glass covers the whole lens, refracting
    /// and catching light across a 4.5× view of where the arrow will land.
    private func lens(at t: CGPoint, g: TargetGeometry) -> some View {
        let p = g.normalized(t)
        let preview = Shot(end: session.currentEnd, x: p.x, y: p.y)
        let size: CGFloat = 70
        let face = TargetFace(shots: session.pending + [preview], currentEnd: session.currentEnd,
                              zoom: 4.5, focus: p, dotSize: 8)
            .frame(width: size, height: size)
            .clipShape(Circle())
        return ZStack {
            face
            // Glass over the whole lens…
            Circle().fill(.clear)
                .frame(width: size, height: size)
                // .regular, not .clear: on watchOS the clear variant draws a green edge.
                .glassEffect(.regular, in: Circle())
            // …with the close-up fading back in sharp toward the centre, so the rings you
            // aim at stay crisp while the edges bend like a real lens.
            face.mask(RadialGradient(stops: [.init(color: .black, location: 0),
                                             .init(color: .black, location: 0.55),
                                             .init(color: .clear, location: 0.95)],
                                     center: .center, startRadius: 0, endRadius: size / 2))
            Circle().strokeBorder(.white.opacity(0.95), lineWidth: 1.2).frame(width: 13, height: 13)
        }
        .shadow(color: .black.opacity(0.5), radius: 6, y: 3)
        .position(x: t.x, y: max(size / 2 - 6, t.y - 56))
        .allowsHitTesting(false)
    }
}

struct WatchScorecardView: View {
    let session: ScoringSession

    var body: some View {
        ScrollView {
            VStack(spacing: 4) {
                HStack {
                    Text("Total").font(.footnote).foregroundStyle(Theme.secondaryText)
                    if WorkoutManager.shared.isActive {
                        HeartRateLabel(bpm: WorkoutManager.shared.heartRate).font(.footnote).padding(.leading, 6)
                    }
                    Spacer()
                    Text("\(session.runningTotal)").font(.system(.headline, design: .rounded)).foregroundStyle(Theme.yellow)
                }
                ForEach(0..<session.round.endsPlanned, id: \.self) { e in
                    let isCurrent = e == session.currentEnd
                    let shots = (session.round.shots(inEnd: e) + (isCurrent ? session.pending : [])).sorted { $0.score > $1.score }
                    if !shots.isEmpty || isCurrent {
                        HStack(spacing: 3) {
                            Text("\(e + 1)").font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(isCurrent ? Theme.yellow : Theme.secondaryText).frame(width: 18)
                            ForEach(0..<session.arrowsPerEnd, id: \.self) { i in
                                ArrowCell(shot: i < shots.count ? shots[i] : nil, isNext: isCurrent && i == shots.count,
                                          height: 22, corner: 6, font: .system(size: 12, weight: .bold, design: .rounded))
                            }
                            Text("\(shots.reduce(0) { $0 + $1.score })").font(.system(size: 13, weight: .semibold, design: .rounded))
                                .frame(width: 26)
                        }
                    }
                }
            }
        }
        .navigationTitle { Text("Scorecard").foregroundStyle(Theme.yellow) }
    }
}

/// Matches watchOS Notes: list with section headers, plus a compose field that
/// brings up the system keyboard / Scribble / dictation.
struct WatchNotesView: View {
    let session: ScoringSession
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Note.modified, order: .reverse) private var notes: [Note]

    var body: some View {
            List {
                TextFieldLink(prompt: Text("Note for End \(session.currentEnd + 1)")) {
                    Label("New Note", systemImage: "square.and.pencil").foregroundStyle(Theme.blue)
                } onSubmit: { text in add(text) }
                let pinned = notes.filter(\.pinned)
                if !pinned.isEmpty { Section("Pinned") { ForEach(pinned) { row($0) } } }
                Section("Notes") { ForEach(notes.filter { !$0.pinned }) { row($0) } }
            }
            .navigationTitle { Text("Notes").foregroundStyle(Theme.blue) }
    }

    private func row(_ n: Note) -> some View {
        NavigationLink {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    Text(n.displayTitle).font(.headline)
                    Text(n.modified.formatted(date: .abbreviated, time: .shortened)).font(.footnote).foregroundStyle(Theme.secondaryText)
                    if let l = n.linkLabel { Text(l).font(.footnote.weight(.semibold)).foregroundStyle(Theme.blue) }
                    Text(n.body).padding(.top, 4)
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(n.displayTitle).font(.headline).lineLimit(1)
                if let l = n.linkLabel { Text(l).font(.footnote).foregroundStyle(Theme.blue) }
                else { Text(n.modified.formatted(date: .omitted, time: .shortened)).font(.footnote).foregroundStyle(Theme.secondaryText) }
            }
        }
    }

    private func add(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let n = Note(body: t, roundID: session.round.id, endIndex: session.currentEnd,
                     linkLabel: "\(session.round.distance) m · End \(session.currentEnd + 1)")
        ctx.insert(n)
        try? ctx.save()
        SyncManager.shared.send(note: n)
    }
}

/// Pause / End over a dark blur, mirroring the iPhone's controls.
struct WatchControlsOverlay: View {
    let session: ScoringSession
    var onResume: () -> Void
    var onEnd: () -> Void
    private var workout = WorkoutManager.shared
    @Environment(\.modelContext) private var ctx

    init(session: ScoringSession, onResume: @escaping () -> Void, onEnd: @escaping () -> Void) {
        self.session = session
        self.onResume = onResume
        self.onEnd = onEnd
    }

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
                .overlay(Color.black.opacity(0.55).ignoresSafeArea())
            VStack(spacing: 6) {
                Text(workout.isPaused ? "Paused" : session.endLabel).font(.headline)
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text(session.round.duration.clock)
                        .font(.system(size: 30, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(Theme.yellow)
                }
                if workout.isActive { HeartRateLabel(bpm: workout.heartRate) }
                if let mark = session.round.sightMark {
                    HStack(spacing: 10) {
                        sightStep("minus") { adjustSight(mark - 0.1) }
                        Label(SightMark.format(mark), systemImage: "scope")
                            .font(.system(.headline, design: .rounded)).foregroundStyle(Theme.yellow)
                        sightStep("plus") { adjustSight(mark + 0.1) }
                    }
                }
                HStack(spacing: 18) {
                    // Like Workout: Pause pauses the Health workout and turns into Resume.
                    if workout.isActive && !workout.isPaused {
                        control("Pause", "pause.fill", Theme.yellow) { workout.pause() }
                    } else {
                        control("Resume", "play.fill", Theme.yellow) {
                            if workout.isPaused { workout.resume() }
                            onResume()
                        }
                    }
                    control("End", "xmark", Theme.red, onEnd)
                }
                .padding(.top, 6)
            }
        }
    }

    private func sightStep(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .bold)).frame(width: 30, height: 30)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Circle())
    }

    /// Mid-round sight change: kept on this round and sent to the iPhone's profile.
    private func adjustSight(_ v: Double) {
        let value = (max(0, v) * 100).rounded() / 100
        session.round.sightMark = value
        SightMark.set(value, for: session.round.distance, in: ctx)
        try? ctx.save()
        SyncManager.shared.send(sightMark: value, distance: session.round.distance)
        WKInterfaceDevice.current().play(.click)
    }

    private func control(_ title: String, _ icon: String, _ color: Color, _ action: @escaping () -> Void) -> some View {
        VStack(spacing: 4) {
            Button(action: action) {
                Image(systemName: icon).font(.system(size: 26, weight: .bold)).foregroundStyle(color).frame(width: 64, height: 64)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.tint(color.opacity(0.35)).interactive(), in: Circle())
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(color)
        }
    }
}

/// Workout-style 3-2-1 before the first end, like the iPhone.
struct WatchCountdownView: View {
    let title: String
    var onDone: () -> Void
    @State private var count = 3
    @State private var progress: CGFloat = 1

    var body: some View {
        VStack(spacing: 8) {
            Text(title).font(.headline)
            ZStack {
                Circle().stroke(Theme.yellow.opacity(0.18), lineWidth: 9)
                Circle().trim(from: 0, to: progress)
                    .stroke(Theme.yellow, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(count)")
                    .font(.system(size: 76, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.yellow)
                    .contentTransition(.numericText(countsDown: true))
            }
            .frame(width: 132, height: 132)
        }
        .task {
            for n in stride(from: 3, through: 1, by: -1) {
                withAnimation(.snappy) { count = n }
                withAnimation(.linear(duration: 1)) { progress = CGFloat(n - 1) / 3 }
                WKInterfaceDevice.current().play(.start)
                try? await Task.sleep(for: .seconds(1))
            }
            onDone()
        }
    }
}

/// Workout-style summary after a Watch round, mirroring the iPhone's: the plot,
/// your score, then the round details.
struct WatchRoundSummaryView: View {
    let round: Round
    var calories: Double
    var onDone: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .bottomLeading) {
                    TargetFace(shots: round.shots, currentEnd: nil, dotSize: 5)
                        .frame(height: 130)
                        .frame(maxWidth: .infinity)
                        .overlay(LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(round.title).font(.headline)
                        HStack(alignment: .firstTextBaseline, spacing: 1) {
                            Text("\(round.total)").font(.system(size: 30, weight: .bold, design: .rounded))
                            Text("/\(round.maxScore)").font(.system(size: 16, weight: .bold, design: .rounded))
                        }
                        .foregroundStyle(Theme.yellow)
                    }
                }
                if !round.isComplete {
                    Text("Ended early · \(round.completedEnds) of \(round.endsPlanned) ends")
                        .font(.footnote).foregroundStyle(Theme.secondaryText)
                }
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                    GridRow {
                        stat("Avg Arrow", String(format: "%.1f", round.avgArrow), Theme.yellow)
                        stat("Avg End", String(format: "%.1f", round.avgEnd), Theme.red)
                    }
                    GridRow {
                        stat("Arrows", "\(round.shots.count)", Theme.blue)
                        stat("Duration", round.duration.clock, Theme.yellow)
                    }
                    if calories > 0 {
                        GridRow {
                            stat("X's", "\(round.xCount)", .white)
                            stat("Active Cal", "\(Int(calories))", Theme.red)
                        }
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                Button(action: onDone) {
                    Text("Done").font(.headline).foregroundStyle(.black).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.yellow)
                .padding(.top, 4)
            }
        }
    }

    private func stat(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.caption2).foregroundStyle(Theme.secondaryText)
            Text(value).font(.system(size: 20, weight: .bold, design: .rounded)).foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
