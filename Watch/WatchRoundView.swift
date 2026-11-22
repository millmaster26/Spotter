import SwiftUI
import SwiftData
import WatchKit

/// Vertical pages while shooting: Plot, Scorecard, Notes, Controls.
struct WatchRoundView: View {
    let round: Round
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var session: ScoringSession
    @State private var page = 0

    init(round: Round) {
        self.round = round
        _session = State(initialValue: ScoringSession(round: round))
    }

    var body: some View {
        TabView(selection: $page) {
            WatchPlotView(session: session, onEndFull: submitEnd, onBack: { page = 3 }).tag(0)
            WatchScorecardView(session: session).tag(1)
            WatchNotesView(session: session).tag(2)
            WatchControlsView(session: session, onResume: { page = 0 }, onEnd: finish).tag(3)
        }
        .tabViewStyle(.verticalPage)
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
            ctx.delete(round); try? ctx.save(); dismiss(); return
        }
        session.finish()
        try? ctx.save()
        SyncManager.shared.send(round: round)
        dismiss()
    }
}

struct WatchPlotView: View {
    let session: ScoringSession
    var onEndFull: () -> Void
    var onBack: () -> Void
    @State private var touch: CGPoint?

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left").font(.system(size: 15, weight: .semibold)).frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Circle())
                Text("End \(min(session.currentEnd + 1, session.round.endsPlanned))").font(.headline)
                Spacer()
            }
            GeometryReader { geo in
                let g = TargetGeometry(size: geo.size, zoom: 1, focus: .zero)
                ZStack {
                    TargetFace(shots: session.allShots, currentEnd: session.currentEnd, dotSize: 5)
                    if let t = touch { lens(at: t, g: g) }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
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
            }
            HStack(spacing: 5) {
                let s = session.pendingSorted
                ForEach(0..<session.arrowsPerEnd, id: \.self) { i in
                    ArrowCell(shot: i < s.count ? s[i] : nil, isNext: i == s.count, height: 24, corner: 7,
                              font: .system(size: 14, weight: .bold, design: .rounded))
                        .frame(width: session.arrowsPerEnd > 4 ? 22 : 30)
                }
            }
        }
        .ignoresSafeArea(edges: .bottom)
    }

    private func lens(at t: CGPoint, g: TargetGeometry) -> some View {
        let p = g.normalized(t)
        let preview = Shot(end: session.currentEnd, x: p.x, y: p.y)
        return TargetFace(shots: [preview], currentEnd: session.currentEnd, zoom: 2.6, focus: p, dotSize: 8)
            .frame(width: 56, height: 56)
            .clipShape(Circle())
            .glassEffect(.clear, in: Circle())
            .position(x: t.x, y: max(28, t.y - 50))
            .allowsHitTesting(false)
    }
}

struct WatchScorecardView: View {
    let session: ScoringSession

    var body: some View {
        ScrollView {
            VStack(spacing: 4) {
                HStack {
                    Text("Scorecard").font(.headline).foregroundStyle(Theme.yellow)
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
    }
}

/// Matches watchOS Notes: list with section headers, plus a compose field that
/// brings up the system keyboard / Scribble / dictation.
struct WatchNotesView: View {
    let session: ScoringSession
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Note.modified, order: .reverse) private var notes: [Note]

    var body: some View {
        NavigationStack {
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

struct WatchControlsView: View {
    let session: ScoringSession
    var onResume: () -> Void
    var onEnd: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            HStack { Text("\(session.round.distance) m").font(.headline).foregroundStyle(Theme.yellow); Spacer() }
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Text(session.round.duration.clock)
                    .font(.system(size: 38, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Theme.yellow)
            }
            Text("\(session.runningTotal) pts · \(session.endLabel)").font(.footnote).foregroundStyle(Theme.secondaryText)
            HStack(spacing: 16) {
                control("Pause", "pause.fill", Theme.yellow, onResume)
                control("End", "xmark", Theme.red, onEnd)
            }
            .padding(.top, 4)
        }
    }

    private func control(_ title: String, _ icon: String, _ color: Color, _ action: @escaping () -> Void) -> some View {
        VStack(spacing: 4) {
            Button(action: action) {
                Image(systemName: icon).font(.system(size: 24, weight: .bold)).foregroundStyle(color).frame(width: 58, height: 58)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.tint(color.opacity(0.35)).interactive(), in: Circle())
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(color)
        }
    }
}
