import SwiftUI

struct AddReminderView: View {
    let date: Date
    let onSave: (String, Date) -> Void
    let onCancel: () -> Void

    @State private var title = ""
    @State private var time: Date
    @FocusState private var isFocused: Bool

    init(date: Date, onSave: @escaping (String, Date) -> Void, onCancel: @escaping () -> Void) {
        self.date = date
        self.onSave = onSave
        self.onCancel = onCancel
        _time = State(initialValue: Self.defaultTime(for: date))
    }

    /// The next full hour today, 9 AM on other days. Starting at the current
    /// minute meant a reminder saved as offered was already overdue and rang at once.
    static func defaultTime(for day: Date, now: Date = Date(), calendar: Calendar = .current) -> Date {
        guard calendar.isDate(day, inSameDayAs: now) else {
            return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
        }
        if let hour = calendar.nextDate(after: now, matching: DateComponents(minute: 0), matchingPolicy: .nextTime),
           calendar.isDate(hour, inSameDayAs: now) { return hour }
        return calendar.date(bySettingHour: 23, minute: 59, second: 0, of: day) ?? day
    }

    /// The selected day combined with the time picker's clock time.
    private var reminderDate: Date? {
        let calendar = Calendar.current
        var components = calendar.dateComponents([.era, .year, .month, .day], from: date)
        let clockTime = calendar.dateComponents([.hour, .minute], from: time)
        components.hour = clockTime.hour
        components.minute = clockTime.minute
        return calendar.date(from: components)
    }

    private var isPast: Bool { reminderDate.map { $0 <= Date() } ?? false }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("New Reminder")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text(date, format: .dateTime.weekday(.wide).day().month(.wide).year())
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 12) {
                TextField("What would you like to remember?", text: $title)
                    .textFieldStyle(.plain)
                    .padding(9)
                    .background(Color(nsColor: .textBackgroundColor).opacity(0.75), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(isFocused ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: isFocused ? 1.5 : 1)
                    }
                    .focused($isFocused)
                    .accessibilityLabel("Reminder title")
                    .onSubmit(save)
                    // Otherwise Esc reaches the popover first and closes it, typing and all.
                    .onKeyPress(.escape) { onCancel(); return .handled }
                HStack {
                    Text("Time")
                    Spacer()
                    DatePicker("Reminder time", selection: $time, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .datePickerStyle(.stepperField)
                        .fixedSize()
                }
                if isPast {
                    Label("That time has already passed.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .symbolRenderingMode(.multicolor)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .popoverActionButton()
                    .keyboardShortcut(.cancelAction)
                Button(action: save) {
                    Label("Add Reminder", systemImage: "plus")
                }
                .popoverActionButton(prominent: true)
                .keyboardShortcut(.defaultAction)
                .disabled(trimmedTitle.isEmpty || isPast)
            }
            .controlSize(.large)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(PopoverCardSurface())
        .onAppear { isFocused = true }
    }

    private func save() {
        guard !trimmedTitle.isEmpty, !isPast, let reminderDate else { return }
        onSave(trimmedTitle, reminderDate)
    }
}
