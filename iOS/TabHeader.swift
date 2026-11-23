import SwiftUI

/// Large title with buttons on the same row, like Workout / Fitness, where the
/// account button sits beside the title instead of in a bar above it.
struct TabHeader<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.largeTitle.bold())
                if let subtitle {
                    Text(subtitle).font(.subheadline).foregroundStyle(Theme.secondaryText)
                }
            }
            Spacer()
            trailing
        }
        .padding(.top, 6)
    }
}

extension TabHeader where Trailing == ProfileButton {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle) { ProfileButton() }
    }
}
