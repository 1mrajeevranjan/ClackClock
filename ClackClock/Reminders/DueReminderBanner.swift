import SwiftUI

/// Lists today's unacknowledged reminders inside the popover; checking one
/// off here acknowledges it.
struct DueReminderBanner: View {
    let reminders: [Reminder]
    var now = Date()
    var maxListHeight: CGFloat = 140
    let onAcknowledge: (Reminder) -> Void

    /// Red is for what's overdue; something due tonight is only coming up.
    /// Same split as the widget's reminder rows.
    private var tint: Color { reminders.contains { $0.date <= now } ? .red : .orange }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ReminderBannerHeader(title: "Due Today", symbol: "bell.fill", tint: tint)

            VStack(alignment: .leading, spacing: 6) {
                ForEach(reminders) { reminder in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        ReminderCheckbox { onAcknowledge(reminder) }
                            .accessibilityLabel("Acknowledge \(reminder.title)")
                        ReminderLine(reminder: reminder, now: now)
                    }
                }
            }
            .scrolls(above: maxListHeight)
        }
        .modifier(ReminderBannerSurface(tint: tint))
    }
}

/// An empty circle that fills on hover, as in Reminders. A filled green tick
/// read as already done.
private struct ReminderCheckbox: View {
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: isHovered ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 15))
                .foregroundStyle(isHovered ? Color.accentColor : Color.secondary)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(PopoverPressStyle())
        .onHover { isHovered = $0 }
        .help("Mark as done")
    }
}

/// Only the bell carries the colour; orange or red caption text on its own wash was hard to read.
struct ReminderBannerHeader: View {
    let title: String
    let symbol: String
    let tint: Color

    var body: some View {
        Label { Text(title) } icon: { Image(systemName: symbol).foregroundStyle(tint) }
            .font(.caption.weight(.semibold))
            .accessibilityAddTraits(.isHeader)
    }
}

struct ReminderBannerSurface: ViewModifier {
    let tint: Color
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        content
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint.opacity(0.08), in: shape)
            .overlay(shape.strokeBorder(tint.opacity(contrast == .increased ? 0.6 : 0.2)))
    }
}
