import SwiftUI
import SwiftData

/// Countdown → live scoring → summary, presented full screen.
struct RoundFlowView: View {
    let round: Round
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx
    @State private var phase: Phase = .countdown
    @State private var session: ScoringSession

    enum Phase { case countdown, live, summary }

    init(round: Round) {
        self.round = round
        _session = State(initialValue: ScoringSession(round: round))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch phase {
            case .countdown:
                CountdownView(title: round.title) {
                    withAnimation(.easeOut(duration: 0.3)) { phase = .live }
                    startWorkout()
                }
            case .live:
                LiveScoringView(session: session, onFinish: finish, onCancel: cancel)
                    .transition(.opacity)
            case .summary:
                RoundSummaryView(round: round, accent: Theme.yellow, onDone: { dismiss() })
                    .transition(.opacity)
            }
        }
        .onAppear {
            if round.sightMark == nil { round.sightMark = SightMark.value(for: round.distance, in: ctx) }
        }
    }

    /// Apple Health archery workout for this round. With a paired Watch the Watch app is
    /// launched to record it (heart rate from the wrist, like lifting apps); otherwise
    /// the iPhone runs the workout itself.
    private func startWorkout() {
        guard WorkoutManager.enabled, WorkoutManager.available else { return }
        let w = WorkoutManager.shared
        let config = WorkoutManager.configuration(distance: round.distance)
        Task {
            if SyncManager.shared.canRecordOnWatch {
                await w.requestAuthorization()
                if (try? await w.store.startWatchApp(toHandle: config)) != nil {
                    w.recordingOnWatch = true
                    w.isActive = true
                    w.startDate = .now
                    return
                }
            }
            await w.start(configuration: config)
        }
    }

    private func endWorkout(save: Bool) {
        let w = WorkoutManager.shared
        let meta = WorkoutManager.metadata(for: round)
        if w.recordingOnWatch {
            SyncManager.shared.sendWorkout(save ? "save" : "discard", metadata: meta)
            w.reset()
        } else {
            Task { await w.end(metadata: meta, save: save) }
        }
    }

    /// Throw the round away: nothing in History, no Health workout.
    private func cancel() {
        endWorkout(save: false)
        ctx.delete(round)
        try? ctx.save()
        dismiss()
    }

    private func finish() {
        if session.round.shots.isEmpty && session.pending.isEmpty {
            endWorkout(save: false)
            ctx.delete(round)   // nothing shot: discard
            try? ctx.save()
            dismiss()
            return
        }
        session.finish()
        try? ctx.save()
        endWorkout(save: true)
        withAnimation(.easeOut(duration: 0.3)) { phase = .summary }
    }
}

/// Apple Workout–style 3-2-1.
struct CountdownView: View {
    let title: String
    var onDone: () -> Void
    @State private var count = 3
    @State private var progress: CGFloat = 1

    var body: some View {
        VStack(spacing: 28) {
            Text(title).font(.title3.weight(.semibold))
            ZStack {
                Circle().stroke(Theme.yellow.opacity(0.18), lineWidth: 14)
                Circle().trim(from: 0, to: progress)
                    .stroke(Theme.yellow, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(count)")
                    .font(.system(size: 150, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.yellow)
                    .contentTransition(.numericText(countsDown: true))
            }
            .frame(width: 260, height: 260)
            Text("Get ready").foregroundStyle(Theme.secondaryText)
        }
        .task {
            for n in stride(from: 3, through: 1, by: -1) {
                withAnimation(.snappy) { count = n }
                withAnimation(.linear(duration: 1)) { progress = CGFloat(n - 1) / 3 }
                try? await Task.sleep(for: .seconds(1))
            }
            onDone()
        }
        .sensoryFeedback(.impact(weight: .heavy), trigger: count)
    }
}
