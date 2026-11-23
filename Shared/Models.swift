import Foundation
import SwiftData

/// One plotted arrow. Coordinates are normalised to the target face:
/// (0, 0) is the centre, a distance of 1 is the outer edge of the white ring.
struct Shot: Codable, Hashable, Identifiable {
    var id = UUID()
    var end: Int        // 0-based end index
    var x: Double       // + right
    var y: Double       // + down

    var radius: Double { (x * x + y * y).squareRoot() }
    var score: Int { ScoringRules.score(radius: radius) }
    var isX: Bool { radius < ScoringRules.xRadius }
    var label: String { ScoringRules.label(score: score, isX: isX) }
}

enum ScoringRules {
    static let xRadius = 0.05

    /// 10-ring World Archery scoring: each ring is a tenth of the face radius.
    static func score(radius r: Double) -> Int {
        guard r < 1 else { return 0 }
        return 10 - Int(r * 10)
    }

    static func label(score: Int, isX: Bool) -> String {
        if isX { return "X" }
        return score == 0 ? "M" : "\(score)"
    }
}

@Model
final class Round {
    @Attribute(.unique) var id: UUID
    var startDate: Date
    var endDate: Date?
    var distance: Int
    var faceCm: Int
    var endsPlanned: Int
    var arrowsPerEnd: Int
    var shots: [Shot]
    var finished: Bool
    /// The sight mark used for this round (last value if it was adjusted mid-round).
    var sightMark: Double? = nil
    /// Came from a CSV import: scores are real, arrow positions are not.
    var imported: Bool = false

    init(id: UUID = UUID(), startDate: Date = .now, distance: Int, faceCm: Int,
         endsPlanned: Int, arrowsPerEnd: Int, shots: [Shot] = [], finished: Bool = false, endDate: Date? = nil) {
        self.id = id
        self.startDate = startDate
        self.distance = distance
        self.faceCm = faceCm
        self.endsPlanned = endsPlanned
        self.arrowsPerEnd = arrowsPerEnd
        self.shots = shots
        self.finished = finished
        self.endDate = endDate
    }

    var title: String { "\(distance) m Round" }
    var total: Int { shots.reduce(0) { $0 + $1.score } }
    var maxScore: Int { endsPlanned * arrowsPerEnd * 10 }
    var completedEnds: Int { arrowsPerEnd > 0 ? shots.count / arrowsPerEnd : 0 }
    var isComplete: Bool { completedEnds >= endsPlanned }
    var xCount: Int { shots.filter(\.isX).count }

    func shots(inEnd end: Int) -> [Shot] { shots.filter { $0.end == end } }

    var avgArrow: Double { shots.isEmpty ? 0 : Double(total) / Double(shots.count) }
    var avgEnd: Double { completedEnds == 0 ? 0 : Double(completedShotsTotal) / Double(completedEnds) }
    private var completedShotsTotal: Int { shots.filter { $0.end < completedEnds }.reduce(0) { $0 + $1.score } }

    var duration: TimeInterval { (endDate ?? .now).timeIntervalSince(startDate) }
    var formatLine: String { "\(distance) m · \(endsPlanned) ends × \(arrowsPerEnd)" }
}

/// The archer's sight setting for one distance, e.g. 70 m → 8.1.
@Model
final class SightMark {
    @Attribute(.unique) var distance: Int
    var value: Double
    var updated: Date

    init(distance: Int, value: Double, updated: Date = .now) {
        self.distance = distance
        self.value = value
        self.updated = updated
    }

    /// "8.1", "4.25" — no trailing zeros.
    static func format(_ v: Double) -> String {
        var s = String(format: "%.2f", v)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }

    @MainActor
    static func value(for distance: Int, in ctx: ModelContext) -> Double? {
        let d = distance
        return (try? ctx.fetch(FetchDescriptor<SightMark>(predicate: #Predicate { $0.distance == d })))?.first?.value
    }

    /// Saves a new mark for a distance (used when adjusting mid-round).
    @MainActor
    static func set(_ value: Double, for distance: Int, in ctx: ModelContext) {
        let d = distance
        if let m = (try? ctx.fetch(FetchDescriptor<SightMark>(predicate: #Predicate { $0.distance == d })))?.first {
            m.value = value; m.updated = .now
        } else {
            ctx.insert(SightMark(distance: distance, value: value))
        }
    }
}

@Model
final class Favorite {
    @Attribute(.unique) var id: UUID
    var distance: Int
    var faceCm: Int
    var ends: Int
    var arrowsPerEnd: Int
    var order: Int

    init(id: UUID = UUID(), distance: Int, faceCm: Int, ends: Int, arrowsPerEnd: Int, order: Int) {
        self.id = id
        self.distance = distance
        self.faceCm = faceCm
        self.ends = ends
        self.arrowsPerEnd = arrowsPerEnd
        self.order = order
    }
}

@Model
final class Note {
    @Attribute(.unique) var id: UUID
    var title: String
    var body: String
    var created: Date
    var modified: Date
    var pinned: Bool
    var roundID: UUID?
    var endIndex: Int?
    var linkLabel: String?   // e.g. "70 m · End 4"
    /// Formatted body (bold, headings, checklists) from the iPhone editor. `body` keeps the
    /// plain text for previews, search and the Watch.
    var richBody: Data? = nil
    /// Photos added from the iPhone editor (not synced to the Watch).
    @Relationship(deleteRule: .cascade, inverse: \NoteAttachment.note) var attachments: [NoteAttachment] = []

    init(id: UUID = UUID(), title: String = "", body: String = "", created: Date = .now,
         pinned: Bool = false, roundID: UUID? = nil, endIndex: Int? = nil, linkLabel: String? = nil) {
        self.id = id
        self.title = title
        self.body = body
        self.created = created
        self.modified = created
        self.pinned = pinned
        self.roundID = roundID
        self.endIndex = endIndex
        self.linkLabel = linkLabel
    }

    var displayTitle: String {
        if !title.isEmpty { return title }
        let first = body.split(separator: "\n").first.map(String.init) ?? ""
        return first.isEmpty ? "New Note" : first
    }
    var preview: String {
        let lines = body.split(separator: "\n").map(String.init)
        let rest = title.isEmpty ? Array(lines.dropFirst()) : lines
        return rest.first ?? "No additional text"
    }
}

@Model
final class NoteAttachment {
    var id: UUID = UUID()
    @Attribute(.externalStorage) var imageData: Data
    var created: Date = Date.now
    var note: Note?

    init(imageData: Data) {
        self.imageData = imageData
    }
}

enum AppStore {
    @MainActor
    static func makeContainer() -> ModelContainer {
        let schema = Schema([Round.self, Favorite.self, Note.self, NoteAttachment.self, SightMark.self])
        let container = try! ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema))
        seedIfNeeded(container.mainContext)
        return container
    }

    /// The app ships with the three rounds almost every archer shoots.
    @MainActor
    static func seedIfNeeded(_ context: ModelContext) {
        let count = (try? context.fetchCount(FetchDescriptor<Favorite>())) ?? 0
        guard count == 0 else { return }
        context.insert(Favorite(distance: 18, faceCm: 40, ends: 10, arrowsPerEnd: 3, order: 0))
        context.insert(Favorite(distance: 50, faceCm: 122, ends: 12, arrowsPerEnd: 6, order: 1))
        context.insert(Favorite(distance: 70, faceCm: 122, ends: 12, arrowsPerEnd: 6, order: 2))
        try? context.save()
    }
}

extension TimeInterval {
    var clock: String {
        let s = Int(self)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }
}
