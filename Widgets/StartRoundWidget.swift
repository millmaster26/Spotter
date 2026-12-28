import WidgetKit
import SwiftUI
import AppIntents

// MARK: Configuration

extension RoundPreset: AppEnum {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Round" }
    static var caseDisplayRepresentations: [RoundPreset: DisplayRepresentation] {
        [.m18: "18 m", .m30: "30 m", .m50: "50 m", .m70: "70 m", .custom: "Custom (New Round)"]
    }
}

/// Edit Widget lets you pick which round one tap starts.
struct StartRoundIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "Start Round" }
    static var description: IntentDescription { "Start scoring a round with one tap." }

    @Parameter(title: "Round", default: .m18)
    var round: RoundPreset
}

// MARK: Timeline

struct StartRoundEntry: TimelineEntry {
    let date: Date
    let preset: RoundPreset
}

struct StartRoundProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> StartRoundEntry { .init(date: .now, preset: .m18) }
    func snapshot(for configuration: StartRoundIntent, in context: Context) async -> StartRoundEntry {
        .init(date: .now, preset: configuration.round)
    }
    func timeline(for configuration: StartRoundIntent, in context: Context) async -> Timeline<StartRoundEntry> {
        Timeline(entries: [.init(date: .now, preset: configuration.round)], policy: .never)
    }
}

// MARK: Views

struct StartRoundWidgetView: View {
    let entry: StartRoundEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular: circular
            case .accessoryRectangular: rectangular
            default: small
            }
        }
        .widgetURL(entry.preset.url)
        .containerBackground(for: .widget) {
            if family == .systemSmall {
                ZStack {
                    Color.black
                    Theme.yellow.opacity(0.16)
                }
            }
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                WidgetTarget().frame(width: 40, height: 40)
                Spacer()
                Image(systemName: entry.preset == .custom ? "plus" : "play.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(Theme.yellow))
            }
            Spacer()
            Text(entry.preset.title)
                .font(.system(size: entry.preset == .custom ? 26 : 34, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .minimumScaleFactor(0.7)
            Text(entry.preset.detail)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.yellow)
        }
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: "target").font(.system(size: 15, weight: .semibold))
                Text(entry.preset.distance.map(String.init) ?? "+")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
            }
        }
        .widgetAccentable()
    }

    private var rectangular: some View {
        HStack(spacing: 8) {
            Image(systemName: "target").font(.title2)
            VStack(alignment: .leading, spacing: 0) {
                Text(entry.preset == .custom ? "New Round" : "Start \(entry.preset.title)").font(.headline)
                Text(entry.preset.distance == nil ? "Spotter" : entry.preset.detail).font(.caption)
            }
            Spacer(minLength: 0)
        }
        .widgetAccentable()
    }
}

/// Small World Archery face for the widget.
struct WidgetTarget: View {
    var body: some View {
        ZStack {
            ForEach(0..<5) { i in
                Circle()
                    .fill([Color.white, Color(white: 0.12), Color(red: 0, green: 0.64, blue: 0.88),
                           Color(red: 0.89, green: 0, blue: 0.17), Color(red: 1, green: 0.82, blue: 0)][i])
                    .padding(CGFloat(i) * 4)
            }
        }
    }
}

// MARK: Widget

struct StartRoundWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "StartRound", intent: StartRoundIntent.self, provider: StartRoundProvider()) { entry in
            StartRoundWidgetView(entry: entry)
        }
        .configurationDisplayName("Start Round")
        .description("Tap to start scoring. Edit the widget to choose 18, 30, 50 or 70 m, or Custom.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

@main
struct ArcheryWidgetBundle: WidgetBundle {
    var body: some Widget {
        StartRoundWidget()
    }
}
