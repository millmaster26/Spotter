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
                CountdownView(title: round.title) { withAnimation(.easeOut(duration: 0.3)) { phase = .live } }
            case .live:
                LiveScoringView(session: session, onFinish: finish)
                    .transition(.opacity)
            case .summary:
                RoundSummaryView(round: round, accent: Theme.yellow, onDone: { dismiss() })
                    .transition(.opacity)
            }
        }
    }

    private func finish() {
        if session.round.shots.isEmpty && session.pending.isEmpty {
            ctx.delete(round)   // nothing shot: discard
            try? ctx.save()
            dismiss()
            return
        }
        session.finish()
        try? ctx.save()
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
