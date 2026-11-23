import Foundation

/// Reads rounds exported from other scoring apps (RISE, spreadsheets, …) as CSV.
///
/// It looks for columns by name, so the order doesn't matter and extra columns are
/// ignored. Recognised headers (case and spacing don't matter):
/// - **date** (required): date, datetime, start, started, session date
/// - **distance** (required): distance, dist, range — "70", "70m" and "70 m" all work
/// - **score**: score, total, points (needed when there are no per-arrow scores)
/// - **face**: face, target, target face, face size
/// - **ends**, **arrows per end**
/// - **X count**: x, xs, x count
/// - **per-arrow scores**, either one column ("10 9 9 X M …" or "10,9,9,…")
///   named arrows / arrow scores / scores, or one column per arrow (arrow 1, arrow 2, … / a1, a2, …)
struct CSVRoundParser {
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
    }

    struct Result {
        var rounds: [ParsedRound] = []
        var skippedRows: [Int] = []          // 1-based line numbers that couldn't be read
        var missingColumns: [String] = []
    }

    static func parse(_ text: String) -> Result {
        var result = Result()
        let lines = rows(text).filter { !$0.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty } }
        guard let header = lines.first else { result.missingColumns = ["date", "distance"]; return result }
        let keys = header.map(normalize)

        func column(_ names: [String]) -> Int? { keys.firstIndex { names.contains($0) } }
        let dateCol = column(["date", "datetime", "start", "started", "starttime", "sessiondate", "scoredate", "time", "day"])
        let distCol = column(["distance", "dist", "distancem", "distancemeters", "range", "metres", "meters"])
        let scoreCol = column(["score", "total", "totalscore", "points", "finalscore"])
        let faceCol = column(["face", "facesize", "target", "targetface", "targetsize", "facecm"])
        let endsCol = column(["ends", "numends", "endcount", "numberofends", "totalends"])
        let apeCol = column(["arrowsperend", "arrowsend", "shotsperend", "ape", "perend"])
        let xCol = column(["x", "xs", "xcount", "numx", "xcnt"])
        let arrowsCol = column(["arrows", "arrowscores", "scores", "arrowvalues", "shots", "values"])
        let perArrowCols = keys.enumerated().compactMap { i, k -> (Int, Int)? in
            for prefix in ["arrow", "a", "shot"] where k.hasPrefix(prefix) {
                if let n = Int(k.dropFirst(prefix.count)) { return (n, i) }
            }
            return nil
        }.sorted { $0.0 < $1.0 }.map(\.1)

        if dateCol == nil { result.missingColumns.append("date") }
        if distCol == nil { result.missingColumns.append("distance") }
        if scoreCol == nil && arrowsCol == nil && perArrowCols.isEmpty { result.missingColumns.append("score") }
        guard result.missingColumns.isEmpty, let dateCol, let distCol else { return result }

        for (n, row) in lines.dropFirst().enumerated() {
            func cell(_ i: Int?) -> String? {
                guard let i, i < row.count else { return nil }
                let v = row[i].trimmingCharacters(in: .whitespacesAndNewlines)
                return v.isEmpty ? nil : v
            }
            guard let date = cell(dateCol).flatMap(parseDate),
                  let distance = cell(distCol).flatMap(firstInt), distance > 0 else {
                result.skippedRows.append(n + 2); continue
            }
            var tokens: [String] = []
            if let joined = cell(arrowsCol) {
                tokens = joined.split(whereSeparator: { " ,;|/\t".contains($0) }).map(String.init)
            } else if !perArrowCols.isEmpty {
                tokens = perArrowCols.compactMap { cell($0) }
            }
            var arrows: [Int] = [], xs: [Bool] = []
            for t in tokens {
                let u = t.uppercased()
                if u == "X" { arrows.append(10); xs.append(true) }
                else if u == "M" || u == "MISS" { arrows.append(0); xs.append(false) }
                else if let v = Int(u), (0...11).contains(v) { arrows.append(min(v, 10)); xs.append(v == 11) }
            }
            let total = cell(scoreCol).flatMap(firstInt) ?? (arrows.isEmpty ? nil : arrows.reduce(0, +))
            guard total != nil else { result.skippedRows.append(n + 2); continue }
            result.rounds.append(ParsedRound(
                date: date, distance: distance,
                faceCm: cell(faceCol).flatMap(firstInt),
                ends: cell(endsCol).flatMap(firstInt),
                arrowsPerEnd: cell(apeCol).flatMap(firstInt),
                total: total,
                xCount: cell(xCol).flatMap(firstInt),
                arrows: arrows, xs: xs))
        }
        return result
    }

    // MARK: Helpers

    static func normalize(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    static func firstInt(_ s: String) -> Int? {
        let digits = s.drop { !$0.isNumber }.prefix { $0.isNumber }
        return Int(digits)
    }

    private static let dateFormats = [
        "yyyy-MM-dd'T'HH:mm:ssZ", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd",
        "MM/dd/yyyy HH:mm", "MM/dd/yyyy h:mm a", "MM/dd/yyyy", "M/d/yyyy", "M/d/yy",
        "dd/MM/yyyy HH:mm", "dd/MM/yyyy", "dd.MM.yyyy", "MMM d, yyyy", "d MMM yyyy", "MMMM d, yyyy",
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
