import SwiftUI

/// What changed in the version just installed, at the top of the popover
/// until it's dismissed.
struct WhatsNewBanner: View {
    @ObservedObject var whatsNew: WhatsNew

    var body: some View {
        if !whatsNew.lines.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    ReminderBannerHeader(title: "What’s New in ClackClock \(whatsNew.version)", symbol: "sparkles", tint: .accentColor)
                    Spacer(minLength: 8)
                    Button("Got It") { whatsNew.dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityLabel("Dismiss what’s new")
                }
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(whatsNew.lines.enumerated()), id: \.offset) { _, line in
                        VStack(alignment: .leading, spacing: 1) {
                            if let title = line.title { Text(title).fontWeight(.semibold) }
                            Text(line.text).foregroundStyle(line.title == nil ? .primary : .secondary)
                        }
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }
                }
                .scrolls(above: 150)
            }
            .modifier(ReminderBannerSurface(tint: .accentColor))
        }
    }
}
