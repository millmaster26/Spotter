import SwiftUI
import SwiftData

struct LiveScoringView: View {
    @Bindable var session: ScoringSession
    var onFinish: () -> Void

    @Environment(\.modelContext) private var ctx
    @State private var zoom: CGFloat = 1
    @State private var focus: CGPoint = .zero
    @State private var pinchStartZoom: CGFloat = 1
    @State private var isPinching = false
    @State private var touch: CGPoint?
    @State private var showAllEnds = false
    @State private var showControls = false
    @State private var noteToEdit: Note?

    private let lensSize: CGFloat = 130
    private let lensLift: CGFloat = 115

    var body: some View {
        ZStack {
            VStack(spacing: 12) {
                header
                targetArea
                endPanel
                actions
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)

            if showControls {
                ControlsOverlay(session: session,
                                onResume: { withAnimation { showControls = false } },
                                onEnd: { showControls = false; onFinish() })
                    .transition(.opacity)
            }
        }
        .sheet(isPresented: $showAllEnds) {
            AllEndsSheet(session: session).presentationDetents([.medium, .large])
        }
        .sheet(item: $noteToEdit) { note in
            NavigationStack { NoteEditorView(note: note) }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: session.pending.count)
    }

    // MARK: Header

    private var header: some View {
        HStack {
            GlassIconButton(systemName: "xmark") { withAnimation { showControls = true } }
            Spacer()
            VStack(spacing: 1) {
                Text(session.endLabel).font(.headline)
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text("\(session.round.distance) m · \(session.round.duration.clock)")
                        .font(.footnote.monospacedDigit()).foregroundStyle(Theme.secondaryText)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 6)
            .glassEffect(.regular, in: Capsule())
            Spacer()
            GlassIconButton(systemName: "list.bullet.clipboard", tint: Theme.blue) { newNote() }
        }
        .padding(.top, 4)
    }

    // MARK: Target

    private var targetArea: some View {
        GeometryReader { geo in
            let g = TargetGeometry(size: geo.size, zoom: zoom, focus: focus)
            ZStack {
                TargetFace(shots: session.allShots, currentEnd: session.currentEnd, zoom: zoom, focus: focus,
                           dotSize: 11)
                if let t = touch, !isPinching {
                    magnifier(at: t, geometry: g, bounds: geo.size)
                }
                if zoom > 1.05 {
                    GlassIconButton(systemName: "arrow.down.right.and.arrow.up.left", size: 40) {
                        withAnimation(.snappy) { zoom = 1; focus = .zero; pinchStartZoom = 1 }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(6)
                }
            }
            .contentShape(Rectangle())
            .clipped()
            .gesture(plotGesture(g))
            .simultaneousGesture(pinchGesture(g))
        }
    }

    private func plotGesture(_ g: TargetGeometry) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                guard !isPinching, !session.endIsFull else { return }
                touch = v.location
            }
            .onEnded { v in
                defer { touch = nil }
                guard !isPinching, !session.endIsFull else { return }
                let p = g.normalized(v.location)
                let r = (p.x * p.x + p.y * p.y).squareRoot()
                guard r < 1.3 else { return }
                withAnimation(.snappy) { session.place(x: p.x, y: p.y) }
            }
    }

    private func pinchGesture(_ g: TargetGeometry) -> some Gesture {
        MagnifyGesture()
            .onChanged { v in
                if !isPinching {
                    isPinching = true
                    touch = nil
                    if zoom <= 1.01 {
                        let p = g.normalized(v.startLocation)
                        focus = CGPoint(x: max(-0.7, min(0.7, p.x)), y: max(-0.7, min(0.7, p.y)))
                    }
                }
                zoom = max(1, min(4, pinchStartZoom * v.magnification))
            }
            .onEnded { _ in
                pinchStartZoom = zoom
                if zoom < 1.05 { withAnimation(.snappy) { zoom = 1; focus = .zero; pinchStartZoom = 1 } }
                Task { try? await Task.sleep(for: .milliseconds(150)); isPinching = false }
            }
    }

    /// Liquid Glass loupe floating above the finger.
    private func magnifier(at t: CGPoint, geometry g: TargetGeometry, bounds: CGSize) -> some View {
        let p = g.normalized(t)
        let preview = Shot(end: session.currentEnd, x: p.x, y: p.y)
        let lensCenter = CGPoint(x: t.x, y: max(lensSize / 2, t.y - lensLift))
        return ZStack {
            TargetFace(shots: session.pending + [preview], currentEnd: session.currentEnd,
                       zoom: zoom * 2.8, focus: p, dotSize: 10)
                .frame(width: lensSize, height: lensSize)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1.5).frame(width: 22, height: 22))
                .glassEffect(.clear, in: Circle())
                .shadow(color: .black.opacity(0.5), radius: 14, y: 8)
            ArrowCell(shot: preview, height: 30, corner: 15,
                      font: .system(size: 16, weight: .bold, design: .rounded))
                .frame(width: 44)
                .offset(y: lensSize / 2 + 22)
        }
        .position(lensCenter)
        .allowsHitTesting(false)
    }

    // MARK: End panel

    private var endPanel: some View {
        VStack(spacing: 10) {
            Capsule().fill(.white.opacity(0.3)).frame(width: 36, height: 5)
            HStack {
                Text("All Ends").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.secondaryText)
                Spacer()
                Text("Total").font(.footnote).foregroundStyle(Theme.secondaryText)
                Text("\(session.runningTotal)").font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.yellow)
            }
            HStack(spacing: 8) {
                let sorted = session.pendingSorted
                ForEach(0..<session.arrowsPerEnd, id: \.self) { i in
                    ArrowCell(shot: i < sorted.count ? sorted[i] : nil, isNext: i == sorted.count,
                              height: session.arrowsPerEnd > 4 ? 44 : 52)
                }
                Text("\(session.pendingTotal)")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .frame(width: 56, height: session.arrowsPerEnd > 4 ? 44 : 52)
                    .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.1)))
            }
        }
        .padding(14)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 28))
        .contentShape(Rectangle())
        .onTapGesture { showAllEnds = true }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            Button { withAnimation(.snappy) { session.undo() } } label: {
                Text("Undo").font(.headline).frame(width: 96, height: 50)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: Capsule())
            .disabled(session.pending.isEmpty)

            Button(action: submit) {
                Text(session.isLastEnd ? "Finish Round" : "Submit End")
                    .font(.headline)
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Capsule().fill(Theme.yellow))
            }
            .buttonStyle(.plain)
            .opacity(session.endIsFull ? 1 : 0.4)
            .disabled(!session.endIsFull)
        }
    }

    private func submit() {
        let done = session.submitEnd()
        try? ctx.save()
        if done { onFinish() }
    }

    private func newNote() {
        let endNumber = session.currentEnd + 1
        let note = Note(roundID: session.round.id, endIndex: session.currentEnd,
                        linkLabel: "\(session.round.distance) m · End \(endNumber)")
        ctx.insert(note)
        noteToEdit = note
    }
}

/// Workout-style Pause / End controls.
struct ControlsOverlay: View {
    let session: ScoringSession
    var onResume: () -> Void
    var onEnd: () -> Void

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
                .onTapGesture(perform: onResume)
            VStack(spacing: 40) {
                VStack(spacing: 6) {
                    Text(session.endLabel).font(.title2.weight(.semibold))
                    Text("\(session.round.distance) m · \(session.round.duration.clock) · \(session.runningTotal) points")
                        .foregroundStyle(Theme.secondaryText)
                }
                HStack(spacing: 44) {
                    bigButton("Pause", icon: "pause.fill", color: Theme.yellow, action: onResume)
                    bigButton("End", icon: "xmark", color: Theme.red, action: onEnd)
                }
                Text("Tap anywhere to resume").font(.footnote).foregroundStyle(Theme.secondaryText)
            }
        }
    }

    private func bigButton(_ title: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        VStack(spacing: 12) {
            Button(action: action) {
                Image(systemName: icon).font(.system(size: 44, weight: .bold)).foregroundStyle(color)
                    .frame(width: 112, height: 112)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.tint(color.opacity(0.35)).interactive(), in: Circle())
            Text(title).font(.headline).foregroundStyle(color)
        }
    }
}

struct AllEndsSheet: View {
    let session: ScoringSession

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack {
                    Text("All Ends").font(.title3.bold())
                    Spacer()
                    Text("Total").foregroundStyle(Theme.secondaryText)
                    Text("\(session.runningTotal)").font(.title3.bold().monospacedDigit()).foregroundStyle(Theme.yellow)
                }
                ScorecardView(round: session.round, pending: session.pending, currentEnd: session.currentEnd)
                HStack(spacing: 8) {
                    statPill("Avg Arrow", String(format: "%.1f", averageArrow))
                    statPill("Avg End", String(format: "%.1f", session.round.avgEnd))
                }
            }
            .padding(20)
        }
    }

    private var averageArrow: Double {
        let s = session.allShots
        return s.isEmpty ? 0 : Double(s.reduce(0) { $0 + $1.score }) / Double(s.count)
    }

    private func statPill(_ label: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(label).font(.footnote.weight(.semibold)).foregroundStyle(Theme.secondaryText)
            Text(value).font(.system(size: 16, weight: .bold, design: .rounded)).foregroundStyle(Theme.yellow)
        }
        .frame(maxWidth: .infinity, minHeight: 40)
        .background(Capsule().fill(.white.opacity(0.08)))
    }
}

struct ScorecardView: View {
    let round: Round
    var pending: [Shot] = []
    var currentEnd: Int? = nil

    var body: some View {
        let ends = round.endsPlanned
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                headerCell("End", width: 30)
                ForEach(0..<round.arrowsPerEnd, id: \.self) { i in headerCell("\(i + 1)") }
                headerCell("Score", width: 44)
                headerCell("Total", width: 44)
            }
            ForEach(0..<ends, id: \.self) { e in row(e) }
        }
    }

    private func row(_ e: Int) -> some View {
        let isCurrent = e == currentEnd
        let shots = (round.shots(inEnd: e) + (isCurrent ? pending : []))
            .sorted { $0.score > $1.score }
        let endScore = shots.reduce(0) { $0 + $1.score }
        let running = (round.shots + (isCurrent ? pending : [])).filter { $0.end <= e }.reduce(0) { $0 + $1.score }
        let small = round.arrowsPerEnd > 4
        return HStack(spacing: 4) {
            Text("\(e + 1)").font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(isCurrent ? Theme.yellow : Theme.secondaryText).frame(width: 30)
            ForEach(0..<round.arrowsPerEnd, id: \.self) { i in
                ArrowCell(shot: i < shots.count ? shots[i] : nil,
                          isNext: isCurrent && i == shots.count,
                          height: 28, corner: 8,
                          font: .system(size: small ? 13 : 15, weight: .bold, design: .rounded))
            }
            Text(shots.isEmpty ? "" : "\(endScore)").font(.system(size: 15, weight: .bold, design: .rounded)).frame(width: 44)
            Text(shots.isEmpty ? "" : "\(running)").font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(isCurrent ? Theme.yellow : Theme.secondaryText).frame(width: 44)
        }
    }

    private func headerCell(_ s: String, width: CGFloat? = nil) -> some View {
        Text(s).font(.caption.weight(.semibold)).foregroundStyle(Theme.secondaryText)
            .frame(maxWidth: width == nil ? .infinity : nil).frame(width: width)
    }
}
