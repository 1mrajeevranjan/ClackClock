import SwiftUI

/// "Thursday, July 16" (or "Thursday, July 16, 2026" with `showYear`) —
/// weekday and date shown above the clock/calendar in the popover, and
/// optionally above the desktop overlay clock.
struct DateHeaderView: View {
    let date: Date
    var showYear: Bool = false

    /// A template, not a fixed pattern, so day and month follow the user's region
    /// like every other date in the popover.
    private var text: String {
        let style = Date.FormatStyle.dateTime.weekday(.wide).month(.wide).day()
        return date.formatted(showYear ? style.year() : style)
    }

    var body: some View {
        Text(text)
            // HIG 9.1: a semantic style (15pt on macOS) rather than a fixed
            // size, so it follows Bold Text and matches system headers.
            .font(.title3.weight(.semibold))
            .foregroundStyle(.primary)
            .accessibilityAddTraits(.isHeader)
    }
}
