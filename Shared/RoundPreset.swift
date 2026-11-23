import Foundation

/// One-tap rounds offered by the widget. The app uses the matching favourite's
/// ends/arrows when there is one, otherwise these defaults.
enum RoundPreset: String, CaseIterable, Codable, Sendable {
    case m18, m30, m50, m70, custom

    var distance: Int? {
        switch self { case .m18: 18; case .m30: 30; case .m50: 50; case .m70: 70; case .custom: nil }
    }
    var face: Int { self == .m18 ? 40 : self == .m30 ? 80 : 122 }
    var ends: Int { self == .m18 ? 10 : 12 }
    var arrows: Int { self == .m18 ? 3 : 6 }
    var title: String { distance.map { "\($0) m" } ?? "Custom" }
    var detail: String { distance == nil ? "New Round" : "\(ends) × \(arrows) · \(face) cm" }

    var url: URL { URL(string: "archery://start/\(rawValue)")! }

    init?(url: URL) {
        guard url.scheme == "archery", url.host == "start",
              let p = RoundPreset(rawValue: url.lastPathComponent) else { return nil }
        self = p
    }
}
