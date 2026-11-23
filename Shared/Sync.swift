import Foundation
import SwiftData
import WatchConnectivity

struct RoundDTO: Codable {
    var id: UUID, startDate: Date, endDate: Date?, distance: Int, faceCm: Int
    var endsPlanned: Int, arrowsPerEnd: Int, shots: [Shot], finished: Bool
    var sightMark: Double?

    init(_ r: Round) {
        id = r.id; startDate = r.startDate; endDate = r.endDate; distance = r.distance; faceCm = r.faceCm
        endsPlanned = r.endsPlanned; arrowsPerEnd = r.arrowsPerEnd; shots = r.shots; finished = r.finished
        sightMark = r.sightMark
    }
}

struct NoteDTO: Codable {
    var id: UUID, title: String, body: String, created: Date, modified: Date, pinned: Bool
    var roundID: UUID?, endIndex: Int?, linkLabel: String?

    init(_ n: Note) {
        id = n.id; title = n.title; body = n.body; created = n.created; modified = n.modified; pinned = n.pinned
        roundID = n.roundID; endIndex = n.endIndex; linkLabel = n.linkLabel
    }
}

struct FavoriteDTO: Codable {
    var id: UUID, distance: Int, faceCm: Int, ends: Int, arrowsPerEnd: Int, order: Int
    init(_ f: Favorite) { id = f.id; distance = f.distance; faceCm = f.faceCm; ends = f.ends; arrowsPerEnd = f.arrowsPerEnd; order = f.order }
}

/// Keeps the phone and watch in step.
/// Watch → phone: finished rounds and new notes (queued, delivered even if the phone app is closed).
/// Phone → watch: favourites and the notes list (latest application context).
final class SyncManager: NSObject, WCSessionDelegate {
    static let shared = SyncManager()
    private var container: ModelContainer?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    #if os(iOS)
    var watchPaired: Bool {
        WCSession.isSupported() && WCSession.default.activationState == .activated && WCSession.default.isPaired
    }
    #endif

    func activate(container: ModelContainer) {
        self.container = container
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    // MARK: Sending

    func send(round: Round) {
        guard WCSession.isSupported(), let data = try? encoder.encode(RoundDTO(round)) else { return }
        WCSession.default.transferUserInfo(["round": data])
    }

    /// Watch → phone: a sight mark changed mid-round.
    func send(sightMark value: Double, distance: Int) {
        guard WCSession.isSupported() else { return }
        WCSession.default.transferUserInfo(["sights": [String(distance): value]])
    }

    func send(note: Note) {
        guard WCSession.isSupported(), let data = try? encoder.encode(NoteDTO(note)) else { return }
        WCSession.default.transferUserInfo(["note": data])
    }

    @MainActor
    func pushContextToWatch() {
        #if os(iOS)
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              WCSession.default.isPaired, WCSession.default.isWatchAppInstalled,
              let ctx = container?.mainContext else { return }
        let favs = (try? ctx.fetch(FetchDescriptor<Favorite>(sortBy: [SortDescriptor(\.order)]))) ?? []
        let notes = (try? ctx.fetch(FetchDescriptor<Note>(sortBy: [SortDescriptor(\.modified, order: .reverse)]))) ?? []
        let marks = (try? ctx.fetch(FetchDescriptor<SightMark>())) ?? []
        let sights = Dictionary(uniqueKeysWithValues: marks.map { (String($0.distance), $0.value) })
        guard let f = try? encoder.encode(favs.map(FavoriteDTO.init)),
              let n = try? encoder.encode(notes.prefix(30).map(NoteDTO.init)) else { return }
        try? WCSession.default.updateApplicationContext(["favorites": f, "notes": n, "sights": sights])
        #endif
    }

    // MARK: Workout relay

    #if os(iOS)
    /// Watch app installed and ready to record a workout for this phone round.
    var canRecordOnWatch: Bool {
        WCSession.isSupported() && WCSession.default.activationState == .activated
            && WCSession.default.isPaired && WCSession.default.isWatchAppInstalled
    }

    /// Tells the Watch to pause / resume / end (save or discard) the workout it is
    /// recording for this phone round.
    func sendWorkout(_ command: String, metadata: [String: Any] = [:]) {
        guard WCSession.isSupported() else { return }
        var payload: [String: Any] = ["workout": command]
        if let data = try? JSONSerialization.data(withJSONObject: metadata) { payload["meta"] = data }
        if WCSession.default.isReachable {
            WCSession.default.sendMessage(payload, replyHandler: nil) { _ in
                WCSession.default.transferUserInfo(payload)
            }
        } else if command == "save" || command == "discard" {
            WCSession.default.transferUserInfo(payload)
        }
    }
    #endif

    #if os(watchOS)
    func sendHeartRate(_ bpm: Double) {
        guard WCSession.isSupported(), WCSession.default.isReachable else { return }
        WCSession.default.sendMessage(["hr": bpm], replyHandler: nil, errorHandler: nil)
    }
    #endif

    // MARK: Receiving

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        Task { @MainActor in self.apply(message) }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.pushContextToWatch() }
    }

    #if os(iOS)
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }
    #endif

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        Task { @MainActor in self.apply(userInfo) }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in self.apply(applicationContext) }
    }

    @MainActor
    private func apply(_ payload: [String: Any]) {
        #if os(iOS)
        if let bpm = payload["hr"] as? Double { WorkoutManager.shared.heartRate = bpm; return }
        #endif
        #if os(watchOS)
        if let command = payload["workout"] as? String {
            let meta = (payload["meta"] as? Data).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
            let w = WorkoutManager.shared
            switch command {
            case "pause": w.pause()
            case "resume": w.resume()
            case "save": Task { await w.end(metadata: meta, save: true) }
            case "discard": Task { await w.end(metadata: [:], save: false) }
            default: break
            }
            return
        }
        #endif
        guard let ctx = container?.mainContext else { return }
        if let data = payload["round"] as? Data, let dto = try? decoder.decode(RoundDTO.self, from: data) {
            let id = dto.id
            let existing = try? ctx.fetch(FetchDescriptor<Round>(predicate: #Predicate { $0.id == id })).first
            let r = existing ?? Round(id: dto.id, startDate: dto.startDate, distance: dto.distance, faceCm: dto.faceCm,
                                      endsPlanned: dto.endsPlanned, arrowsPerEnd: dto.arrowsPerEnd)
            r.shots = dto.shots; r.finished = dto.finished; r.endDate = dto.endDate; r.sightMark = dto.sightMark
            if existing == nil { ctx.insert(r) }
        }
        if let data = payload["note"] as? Data, let dto = try? decoder.decode(NoteDTO.self, from: data) {
            upsert(dto, in: ctx)
        }
        if let data = payload["notes"] as? Data, let dtos = try? decoder.decode([NoteDTO].self, from: data) {
            dtos.forEach { upsert($0, in: ctx) }
            #if os(watchOS)
            // The phone's list is the full set: drop notes it no longer has (deleted or erased
            // there), but keep ones written on the Watch in the last few minutes that may
            // still be on their way to the phone.
            let keep = Set(dtos.map(\.id))
            let recent = Date.now.addingTimeInterval(-600)
            for n in (try? ctx.fetch(FetchDescriptor<Note>())) ?? [] where !keep.contains(n.id) && n.created < recent {
                ctx.delete(n)
            }
            #endif
        }
        if let sights = payload["sights"] as? [String: Double] {
            #if os(watchOS)
            for m in (try? ctx.fetch(FetchDescriptor<SightMark>())) ?? [] where sights[String(m.distance)] == nil { ctx.delete(m) }
            #endif
            for (d, v) in sights { if let d = Int(d) { SightMark.set(v, for: d, in: ctx) } }
        }
        if let data = payload["favorites"] as? Data, let dtos = try? decoder.decode([FavoriteDTO].self, from: data) {
            let current = (try? ctx.fetch(FetchDescriptor<Favorite>())) ?? []
            current.forEach { ctx.delete($0) }
            dtos.forEach { ctx.insert(Favorite(id: $0.id, distance: $0.distance, faceCm: $0.faceCm, ends: $0.ends,
                                               arrowsPerEnd: $0.arrowsPerEnd, order: $0.order)) }
        }
        try? ctx.save()
        #if os(iOS)
        pushContextToWatch()
        #endif
    }

    @MainActor
    private func upsert(_ dto: NoteDTO, in ctx: ModelContext) {
        let id = dto.id
        let existing = try? ctx.fetch(FetchDescriptor<Note>(predicate: #Predicate { $0.id == id })).first
        let n = existing ?? Note(id: dto.id, created: dto.created)
        n.title = dto.title; n.body = dto.body; n.modified = dto.modified; n.pinned = dto.pinned
        n.roundID = dto.roundID; n.endIndex = dto.endIndex; n.linkLabel = dto.linkLabel
        if existing == nil { ctx.insert(n) }
    }
}
