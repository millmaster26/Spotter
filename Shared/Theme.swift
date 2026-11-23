import SwiftUI

/// App-wide colors. Each tab has its own accent, matching the Figma designs.
enum Theme {
    static let yellow = Color(red: 1, green: 214 / 255, blue: 10 / 255)   // Scoring
    static let red = Color(red: 1, green: 69 / 255, blue: 58 / 255)       // History
    static let blue = Color(red: 10 / 255, green: 132 / 255, blue: 1)     // Notes
    static let green = Color(red: 52 / 255, green: 199 / 255, blue: 89 / 255) // Plotted arrows
    static let card = Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255)
    static let secondaryText = Color(red: 235 / 255, green: 235 / 255, blue: 245 / 255).opacity(0.6)

    /// World Archery face colours, outer ring (1) to inner ring (10).
    static let faceRings: [Color] = [
        .white, .white,
        Color(red: 0.10, green: 0.10, blue: 0.10), Color(red: 0.10, green: 0.10, blue: 0.10),
        Color(red: 0, green: 0.64, blue: 0.88), Color(red: 0, green: 0.64, blue: 0.88),
        Color(red: 0.89, green: 0, blue: 0.17), Color(red: 0.89, green: 0, blue: 0.17),
        Color(red: 1, green: 0.82, blue: 0), Color(red: 1, green: 0.82, blue: 0),
    ]

    /// Cell colours for an arrow value (background, foreground).
    static func cellColors(score: Int) -> (Color, Color) {
        switch score {
        case 9...10: return (yellow, .black)
        case 7...8: return (red, .white)
        case 5...6: return (blue, .white)
        case 3...4: return (Color(white: 0.25), .white)
        case 1...2: return (Color(white: 0.85), .black)
        default: return (Color(white: 0.3), .white)
        }
    }
}

extension Date {
    /// Real dates, never "3 days ago": the time for today, "Nov 18" this year, "Nov 18, 2025" before.
    var shortLabel: String {
        let cal = Calendar.current
        if cal.isDateInToday(self) { return formatted(date: .omitted, time: .shortened) }
        if cal.isDate(self, equalTo: .now, toGranularity: .year) { return formatted(.dateTime.month(.abbreviated).day()) }
        return formatted(.dateTime.month(.abbreviated).day().year())
    }
}
