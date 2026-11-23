import Foundation

/// Reads rounds exported from other scoring apps (RISE, spreadsheets, …) as CSV.
///
/// It looks for columns by name, so the order doesn't matter and extra columns are
/// ignored. Recognised headers (case and spacing don't matter):
/// - **date** (required): date, datetime, start, started, session date
/// - **distance** (required): distance, dist, range — "70", "70m" and "70 m" all work
/// - **score**: score, total, points (needed when there are no per-arrow scores)
/// - **face**: face, target, target face, face size
/// - **ends**, **arrows per end**, **duration** ("32:02"), **notes**
/// - **X count**: x, xs, x count
/// - **per-arrow scores**, either one column ("10 9 9 X M …" or "10,9,9,…")
///   named arrows / arrow scores / scores, or one column per arrow (arrow 1, arrow 2, … / a1, a2, …)
///
/// A file can also hold a second table, after a blank line, with one row per arrow
/// (End, Arrow Score and optionally X/Y coordinates) for the round above it. That's
/// how RISE exports a round.
struct CSVRoundParser {
    struct Point: Equatable { var x: Double; var y: Double }

    struct ParsedRound: Equatable {
        var date: Date
        var distance: Int
        var faceCm: Int?
        var ends: Int?
        var arrowsPerEnd: Int?
        var total: Int?
        var xCount: Int?
        /// Arrow values in order, 0–10 (X counts as 10 and is flagged in `xs`).
        var arrows: [Int]
        var xs: [Bool]
        /// 0-based end of each arrow when the file says so (otherwise filled in by arrows per end).
        var arrowEnds: [Int] = []
        /// Where each arrow hit, normalised like `Shot` (centre 0, outer edge 1, +y down).
        /// Empty unless the file has coordinates for every arrow.
        var positions: [Point] = []
        var duration: TimeInterval? = nil
        var notes: String? = nil
    }

    struct Result {
        var rounds: [ParsedRound] = []
        var skippedRows: [Int] = []          // 1-based line numbers that couldn't be read
        var missingColumns: [String] = []
    }

    private typealias Line = (number: Int, cells: [String])

    static func parse(_ text: String) -> Result {
        var result = Result()

        // Split into tables at blank lines. A block whose first row isn't a header we know
        // just carries on the table above it.
        var tables: [[Line]] = []
        var current: [Line] = []
        var afterBlank = false
        for (i, row) in rows(text).enumerated() {
            if row.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) { afterBlank = true; continue }
            if afterBlank, !current.isEmpty, isHeader(row) { tables.append(current); current = [] }
            afterBlank = false
            current.append((i + 1, row))
        }
        if !current.isEmpty { tables.append(current) }
        guard !tables.isEmpty else { result.missingColumns = ["date", "distance"]; return result }

        for table in tables {
            let keys = table[0].cells.map(normalize)
            if isArrowTable(keys) {
                // Per-arrow detail for the round just above it.
                guard let last = result.rounds.indices.last else {
                    result.skippedRows += table.dropFirst().map(\.number); continue
                }
                readArrows(table, keys: keys, into: &result.rounds[last], skipped: &result.skippedRows)
            } else {
                readRounds(table, keys: keys, into: &result)
            }
        }
        // Only complain about columns when nothing in the file could be read.
        if !result.rounds.isEmpty { result.missingColumns = [] }
        return result
    }

    // MARK: Round table

    private static func readRounds(_ table: [Line], keys: [String], into result: inout Result) {
        func column(_ names: [String]) -> Int? { firstColumn(keys, names) }
        let dateCol = column(dateNames)
        let distCol = column(["distance", "dist", "distancem", "distancemeters", "range", "metres", "meters"])
        let scoreCol = column(["score", "total", "totalscore", "points", "finalscore"])
        let faceCol = column(["face", "facesize", "targetface", "target", "targetsize", "facecm"])
        let endsCol = column(["ends", "numends", "endcount", "numberofends", "totalends"])
        let apeCol = column(["arrowsperend", "arrowsend", "shotsperend", "ape", "perend"])
        let xCol = column(["x", "xs", "xcount", "numx", "xcnt"])
        let arrowsCol = column(["arrows", "arrowscores", "scores", "arrowvalues", "shots", "values"])
        let notesCol = column(["notes", "note", "comments", "comment", "description"])
        let durationCol = column(["duration", "elapsed", "elapsedtime", "totaltime", "time"]).flatMap { $0 == dateCol ? nil : $0 }
        let perArrowCols = keys.enumerated().compactMap { i, k -> (Int, Int)? in
            for prefix in ["arrow", "a", "shot"] where k.hasPrefix(prefix) {
                if let n = Int(k.dropFirst(prefix.count)) { return (n, i) }
            }
            return nil
        }.sorted { $0.0 < $1.0 }.map(\.1)

        var missing: [String] = []
        if dateCol == nil { missing.append("date") }
        if distCol == nil { missing.append("distance") }
        if scoreCol == nil && arrowsCol == nil && perArrowCols.isEmpty { missing.append("score") }
        guard missing.isEmpty, let dateCol, let distCol else {
            if result.missingColumns.isEmpty { result.missingColumns = missing }
            return
        }

        for line in table.dropFirst() {
            let row = line.cells
            func cell(_ i: Int?) -> String? {
                guard let i, i < row.count else { return nil }
                let v = row[i].trimmingCharacters(in: .whitespacesAndNewlines)
                return v.isEmpty ? nil : v
            }
            guard let date = cell(dateCol).flatMap(parseDate),
                  let distance = cell(distCol).flatMap(firstInt), distance > 0 else {
                result.skippedRows.append(line.number); continue
            }
            var tokens: [String] = []
            if let joined = cell(arrowsCol) {
                tokens = joined.split(whereSeparator: { " ,;|/\t".contains($0) }).map(String.init)
            } else if !perArrowCols.isEmpty {
                tokens = perArrowCols.compactMap { cell($0) }
            }
            var arrows: [Int] = [], xs: [Bool] = []
            for t in tokens {
                if let (v, isX) = arrowValue(t) { arrows.append(v); xs.append(isX) }
            }
            let total = cell(scoreCol).flatMap(firstInt) ?? (arrows.isEmpty ? nil : arrows.reduce(0, +))
            guard total != nil else { result.skippedRows.append(line.number); continue }
            result.rounds.append(ParsedRound(
                date: date, distance: distance,
                faceCm: cell(faceCol).flatMap(firstInt),
                ends: cell(endsCol).flatMap(firstInt),
                arrowsPerEnd: cell(apeCol).flatMap(firstInt),
                total: total,
                xCount: cell(xCol).flatMap(firstInt),
                arrows: arrows, xs: xs,
                duration: cell(durationCol).flatMap(parseDuration),
                notes: cell(notesCol)))
        }
    }

    // MARK: Arrow table (one row per arrow)

    private static let arrowScoreNames = ["arrowscore", "score", "arrowvalue", "value", "arrow", "points"]
    private static let endNames = ["end", "endnumber", "endno", "endindex", "endnum"]

    private static func isArrowTable(_ keys: [String]) -> Bool {
        firstColumn(keys, dateNames) == nil && firstColumn(keys, endNames) != nil
            && firstColumn(keys, arrowScoreNames) != nil
    }

    private static func readArrows(_ table: [Line], keys: [String], into round: inout ParsedRound, skipped: inout [Int]) {
        let endCol = firstColumn(keys, endNames)!
        let scoreCol = firstColumn(keys, arrowScoreNames)!
        let xCol = firstColumn(keys, ["arrowxcoordinate", "xcoordinate", "xcoord", "xpos", "x"])
        let yCol = firstColumn(keys, ["arrowycoordinate", "ycoordinate", "ycoord", "ypos", "y"])

        var arrows: [Int] = [], xs: [Bool] = [], ends: [Int] = [], raw: [Point?] = []
        for line in table.dropFirst() {
            let row = line.cells
            func cell(_ i: Int?) -> String? {
                guard let i, i < row.count else { return nil }
                let v = row[i].trimmingCharacters(in: .whitespacesAndNewlines)
                return v.isEmpty ? nil : v
            }
            guard let end = cell(endCol).flatMap(firstInt), let (v, isX) = cell(scoreCol).flatMap(arrowValue) else {
                skipped.append(line.number); continue
            }
            arrows.append(v); xs.append(isX); ends.append(end)
            if let x = cell(xCol).flatMap(Double.init), let y = cell(yCol).flatMap(Double.init) {
                raw.append(Point(x: x, y: y))
            } else { raw.append(nil) }
        }
        guard !arrows.isEmpty else { return }
        round.arrows = arrows
        round.xs = xs
        let firstEnd = ends.min() ?? 0
        round.arrowEnds = ends.map { $0 - firstEnd }
        round.ends = max(round.ends ?? 0, (round.arrowEnds.max() ?? 0) + 1)
        let points = raw.compactMap { $0 }
        round.positions = points.count == raw.count ? normalisedPositions(points) : []
    }

    /// RISE plots on a 1000 × 1000 face (centre 500, 500; outer edge at 500). Values that
    /// already look normalised (all within ±1.5) are kept as they are.
    private static func normalisedPositions(_ points: [Point]) -> [Point] {
        let looksNormalised = points.allSatisfy { abs($0.x) <= 1.5 && abs($0.y) <= 1.5 }
        if looksNormalised { return points }
        return points.map { Point(x: ($0.x - 500) / 500, y: ($0.y - 500) / 500) }
    }

    // MARK: Helpers

    private static let dateNames = ["date", "datetime", "start", "started", "starttime", "sessiondate", "scoredate", "day", "time"]

    private static func firstColumn(_ keys: [String], _ names: [String]) -> Int? {
        for n in names { if let i = keys.firstIndex(of: n) { return i } }
        return nil
    }

    private static func isHeader(_ row: [String]) -> Bool {
        let keys = row.map(normalize)
        return isArrowTable(keys) || firstColumn(keys, dateNames) != nil
    }

    /// "X", "10", "M", and RISE's line-cutter suffix ("8_IO", "X_IO").
    static func arrowValue(_ token: String) -> (Int, Bool)? {
        let u = token.uppercased().prefix { $0.isLetter || $0.isNumber }
        if u == "X" { return (10, true) }
        if u == "M" || u == "MISS" { return (0, false) }
        if let v = Int(u), (0...11).contains(v) { return (min(v, 10), v == 11) }
        return nil
    }

    static func normalize(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    static func firstInt(_ s: String) -> Int? {
        let digits = s.drop { !$0.isNumber }.prefix { $0.isNumber }
        return Int(digits)
    }

    /// "32:02" (minutes:seconds) or "1:05:30" (hours:minutes:seconds).
    static func parseDuration(_ s: String) -> TimeInterval? {
        let parts = s.split(separator: ":").map { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count >= 2, parts.count <= 3, parts.allSatisfy({ $0 != nil }) else { return nil }
        let n = parts.map { $0! }
        let seconds = n.count == 3 ? n[0] * 3600 + n[1] * 60 + n[2] : n[0] * 60 + n[1]
        return seconds > 0 ? TimeInterval(seconds) : nil
    }

    private static let dateFormats = [
        "yyyy-MM-dd'T'HH:mm:ssZ", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd",
        "MM/dd/yyyy HH:mm", "MM/dd/yyyy h:mm a", "MM/dd/yyyy", "M/d/yyyy", "M/d/yy",
        "dd/MM/yyyy HH:mm", "dd/MM/yyyy", "dd.MM.yyyy", "MMM d, yyyy", "d MMM yyyy", "MMMM d, yyyy",
        "HH:mm-MMM-dd-yyyy", "H:mm-MMM-d-yyyy",   // RISE: 09:46-Nov-21-2026
    ]

    static func parseDate(_ s: String) -> Date? {
        if let d = ISO8601DateFormatter().date(from: s) { return d }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        for format in dateFormats {
            f.dateFormat = format
            if let d = f.date(from: s) { return d }
        }
        return nil
    }

    /// Splits CSV text into rows of fields, honouring quotes ("a, b" stays one field).
    static func rows(_ text: String) -> [[String]] {
        let delimiter: Character = {
            let first = text.prefix { $0 != "\n" }
            return first.filter { $0 == ";" }.count > first.filter { $0 == "," }.count ? ";" : ","
        }()
        var rows: [[String]] = [], row: [String] = [], field = ""
        var inQuotes = false
        var it = text.replacingOccurrences(of: "\r\n", with: "\n").makeIterator()
        while let c = it.next() {
            if inQuotes {
                if c == "\"" {
                    if let n = it.next() {
                        if n == "\"" { field.append("\"") }
                        else {
                            inQuotes = false
                            if n == delimiter { row.append(field); field = "" }
                            else if n == "\n" { row.append(field); rows.append(row); row = []; field = "" }
                            else { field.append(n) }
                        }
                    } else { inQuotes = false }
                } else { field.append(c) }
            } else if c == "\"" { inQuotes = true }
            else if c == delimiter { row.append(field); field = "" }
            else if c == "\n" { row.append(field); rows.append(row); row = []; field = "" }
            else { field.append(c) }
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows
    }
}
