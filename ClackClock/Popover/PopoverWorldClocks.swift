import SwiftUI

/// The world clocks set to show in the popover, one row each, under the local
/// time and in its flip-card style.
struct PopoverWorldClocks: View {
    let timeProvider: TimeProvider
    @ObservedObject var settings: AppSettings
    @ObservedObject var presentation: PopoverPresentation

    private var clocks: [WorldClock] { settings.worldClocks.filter(\.showsInPopover) }

    /// Rows take the start of the minute, not the tick, so SwiftUI skips all of
    /// them on the 59 seconds in between.
    private var minute: Date {
        let seconds = presentation.tick(from: timeProvider).date.timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: (seconds / 60).rounded(.down) * 60)
    }

    var body: some View {
        // One width for every row keeps the digits in columns when only some clocks show AM/PM.
        let width = SplitFlapClockFace.idealSize(
            scale: WorldClockRow.clockScale, compact: false, showPedestal: false,
            showMeridiem: clocks.contains { $0.timeFormat == .twelveHour }, showSeconds: false,
            meridiemCards: settings.meridiemStyle.cards(isPM: false).count
        ).width
        VStack(spacing: 8) {
            ForEach(clocks) { clock in
                WorldClockRow(clock: clock, date: minute, clockWidth: width,
                              meridiemStyle: settings.meridiemStyle, fontName: settings.widgetFont.postscriptName)
            }
        }
    }
}

private struct WorldClockRow: View {
    static let clockScale: CGFloat = 0.36

    let clock: WorldClock
    let date: Date
    let clockWidth: CGFloat
    let meridiemStyle: MeridiemStyle
    let fontName: String?

    var body: some View {
        let weekday = WorldClock.weekday(in: clock.timeZone, at: date)
        HStack(spacing: 8) {
            Text(clock.displayName)
                .font(.body.weight(.medium))
                .truncationMode(.tail)
            if let weekday {
                Text(weekday)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .layoutPriority(1)
            }
            Spacer(minLength: 0)
            // No seconds: they're the same in every zone, and the local clock above shows them.
            SplitFlapClockFace(
                tick: ClockTick.at(date: date, calendar: ClockTick.calendar(for: clock.timeZone)),
                scale: Self.clockScale,
                showPedestal: false,
                meridiemStyle: meridiemStyle,
                timeFormat: clock.timeFormat,
                glassCard: true,
                showOwnGlassPanel: false,
                fontName: fontName,
                showSeconds: false
            )
            .frame(width: clockWidth, alignment: .leading)
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(clock.displayName): " + [weekday, OverlayContentView.spokenTime(date, showDate: false, timeZone: clock.timeZone)]
            .compactMap { $0 }.joined(separator: ", "))
    }
}
