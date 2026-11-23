import SwiftUI

/// Spacing measured from the Fitness app (Summary tab) so every tab lines up the same:
/// 20 pt side margins, 10 pt between cards, 16 pt inside cards.
enum Layout {
    static let margin: CGFloat = 20
    static let cardSpacing: CGFloat = 10
    static let cardPadding: CGFloat = 16
    static let cardRadius: CGFloat = 24
    /// Space between the large title row and the first card.
    static let titleToContent: CGFloat = 20
    /// Gap above an in-page section header ("Sessions", "Round Details").
    static let sectionGap: CGFloat = 26
}

/// Large title with buttons on the same row, like Workout / Fitness, where the
/// account button sits beside the title instead of in a bar above it.
struct TabHeader<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: Trailing

    var body: some View {
        // Buttons centre on the title line (not title + subtitle), like Fitness.
        HStack(alignment: .titleCenter, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.largeTitle.bold())
                    .alignmentGuide(.titleCenter) { $0[VerticalAlignment.center] }
                if let subtitle {
                    Text(subtitle).font(.subheadline).foregroundStyle(Theme.secondaryText)
                }
            }
            Spacer()
            trailing.alignmentGuide(.titleCenter) { $0[VerticalAlignment.center] }
        }
        // Matches Fitness's title position; must not go negative or list rows clip the photo.
        .padding(.top, 1)
        .padding(.bottom, Layout.titleToContent)
    }
}

extension TabHeader where Trailing == ProfileButton {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle) { ProfileButton() }
    }
}

extension VerticalAlignment {
    private enum TitleCenter: AlignmentID {
        static func defaultValue(in d: ViewDimensions) -> CGFloat { d[VerticalAlignment.center] }
    }
    static let titleCenter = VerticalAlignment(TitleCenter.self)
}
