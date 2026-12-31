import SwiftUI

struct CalendarNavigation {
    enum Level { case days, months, years }

    let calendar: Calendar
    private(set) var displayedMonth: Date
    var selectedDate: Date
    private(set) var level: Level = .days

    init(date: Date = Date(), calendar: Calendar = .current) {
        self.calendar = calendar
        displayedMonth = calendar.dateInterval(of: .month, for: date)?.start ?? date
        selectedDate = calendar.startOfDay(for: date)
    }

    var year: Int { calendar.component(.year, from: displayedMonth) }

    var yearPage: ClosedRange<Int> {
        let start = ((year - 1) / 12) * 12 + 1
        return start...min(start + 11, 9999)
    }

    var months: [Date] {
        guard let start = calendar.dateInterval(of: .year, for: displayedMonth)?.start,
              let range = calendar.range(of: .month, in: .year, for: displayedMonth) else { return [] }
        return range.compactMap { calendar.date(byAdding: .month, value: $0 - range.lowerBound, to: start) }
    }

    var weeks: [[Date?]] {
        guard let range = calendar.range(of: .day, in: .month, for: displayedMonth) else { return [] }
        let weekday = calendar.component(.weekday, from: displayedMonth)
        let blanks = (weekday - calendar.firstWeekday + 7) % 7
        let dates = range.compactMap { calendar.date(byAdding: .day, value: $0 - range.lowerBound, to: displayedMonth) }
        let cells = Array<Date?>(repeating: nil, count: blanks) + dates.map { Optional($0) }
        let padded = cells + Array<Date?>(repeating: nil, count: (7 - cells.count % 7) % 7)
        return stride(from: 0, to: padded.count, by: 7).map { Array(padded[$0..<$0 + 7]) }
    }

    mutating func showLargerRange() {
        switch level {
        case .days: level = .months
        case .months: level = .years
        case .years: break
        }
    }

    mutating func showSmallerRange(today: Date = Date()) {
        switch level {
        case .years: level = .months
        case .months: self = CalendarNavigation(date: today, calendar: calendar)
        case .days: break
        }
    }

    func pageTarget(by direction: Int) -> Date? {
        let target: Date?
        if level == .years {
            var components = calendar.dateComponents([.era, .month], from: displayedMonth)
            components.year = yearPage.lowerBound + direction * 12
            components.day = 1
            target = calendar.date(from: components)
        } else {
            target = calendar.date(byAdding: level == .days ? .month : .year, value: direction, to: displayedMonth)
        }
        guard let date = target,
              (1...9999).contains(calendar.component(.year, from: date)),
              calendar.component(.era, from: date) == calendar.component(.era, from: displayedMonth) else { return nil }
        return date
    }

    mutating func page(by direction: Int) {
        guard let date = pageTarget(by: direction) else { return }
        selectedDate = level == .days
            ? (calendar.date(byAdding: .month, value: direction, to: selectedDate) ?? date)
            : date
        displayedMonth = date
    }

    /// Arrow keys move the selection by day or week, turning the page at a month's edge.
    mutating func moveSelection(byDays days: Int) {
        guard level == .days, let date = calendar.date(byAdding: .day, value: days, to: selectedDate),
              let month = calendar.dateInterval(of: .month, for: date)?.start,
              (1...9999).contains(calendar.component(.year, from: date)),
              calendar.component(.era, from: date) == calendar.component(.era, from: displayedMonth) else { return }
        selectedDate = date
        displayedMonth = month
    }

    func isShowing(_ today: Date) -> Bool {
        level == .days && calendar.isDate(selectedDate, inSameDayAs: today)
            && calendar.isDate(displayedMonth, equalTo: today, toGranularity: .month)
    }

    mutating func chooseYear(_ year: Int) {
        guard (1...9999).contains(year) else { return }
        var components = calendar.dateComponents([.era, .month], from: displayedMonth)
        components.year = year
        components.day = 1
        guard let date = calendar.date(from: components) else { return }
        displayedMonth = date
        selectedDate = date
        level = .months
    }

    mutating func chooseMonth(_ date: Date) {
        guard calendar.isDate(date, equalTo: displayedMonth, toGranularity: .year),
              let start = calendar.dateInterval(of: .month, for: date)?.start else { return }
        displayedMonth = start
        selectedDate = start
        level = .days
    }
}

struct CalendarMonthView: View {
    @ObservedObject var reminderStore: ReminderStore
    @Binding var navigation: CalendarNavigation
    var today = Date()
    var isVisible = true
    @State private var addingReminderFor: Date?
    @State private var hoveredDate: Date?
    @State private var hoveredCell: Date?
    @State private var hoverTask: Task<Void, Never>?
    @State private var presentationID = 0
    @FocusState private var gridFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var calendar: Calendar { navigation.calendar }
    private static let rowSpacing: CGFloat = 8
    private static let daySize: CGFloat = 30
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    private var title: String {
        switch navigation.level {
        case .days: return navigation.displayedMonth.formatted(.dateTime.month(.wide).year())
        case .months: return String(navigation.year)
        case .years: return "\(navigation.yearPage.lowerBound)–\(navigation.yearPage.upperBound)"
        }
    }

    private var pageUnit: String {
        switch navigation.level {
        case .days: return "month"
        case .months: return "year"
        case .years: return "12 years"
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            if let date = addingReminderFor {
                // Inline presentation avoids unreliable nested NSPopovers and fits the form's height.
                AddReminderView(date: date, onSave: { title, preciseDate in
                    reminderStore.add(title: title, date: preciseDate)
                    addingReminderFor = nil
                }, onCancel: { addingReminderFor = nil })
            } else {
                navigationHeader
                switch navigation.level {
                case .days: dayGrid
                case .months: monthGrid
                case .years: yearGrid
                }
                if navigation.level == .days {
                    Divider()
                    selectedDayReminders
                    HStack {
                        Text(navigation.selectedDate, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button { addReminder(for: navigation.selectedDate) } label: {
                            Label("Add Reminder", systemImage: "plus")
                        }
                        .popoverActionButton(prominent: true)
                        .controlSize(.large)
                        .buttonBorderShape(.capsule)
                        .tint(.accentColor)
                        .environment(\.controlActiveState, .active)
                        .keyboardShortcut("n", modifiers: .command)
                        .disabled(isPast(navigation.selectedDate))
                        .help(isPast(navigation.selectedDate) ? "Reminders can’t be set for a day that has passed"
                              : "Add reminder for the selected date (⌘N)")
                    }
                }
            }
        }
        .modifier(PopoverEntrance(trigger: presentationID))
        .onChange(of: navigation.displayedMonth) { _, _ in clearHover(); presentationID += 1 }
        .onChange(of: navigation.level) { _, _ in clearHover(); presentationID += 1 }
        .onChange(of: addingReminderFor) { _, _ in presentationID += 1 }
        .onAppear { gridFocused = true }
        .onChange(of: isVisible) { _, visible in if visible { gridFocused = true } }
        .onChange(of: addingReminderFor) { _, date in if date == nil { gridFocused = true } }
        .onDisappear(perform: clearHover)
        .accessibilityActions {
            if navigation.level != .days {
                Button(navigation.level == .years ? "Back to months" : "Back to today’s calendar") {
                    navigation.showSmallerRange()
                }
            }
        }
    }

    /// The selected day's reminders, each removable. Today's are already
    /// listed under Due Today; any other day's could be seen only by hovering
    /// and couldn't be deleted at all until they rang.
    @ViewBuilder
    private var selectedDayReminders: some View {
        let reminders = calendar.isDate(navigation.selectedDate, inSameDayAs: today) ? []
            : reminderStore.reminders(on: navigation.selectedDate).sorted { $0.date < $1.date }
        if !reminders.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(reminders) { reminder in
                    HStack(spacing: 8) {
                        // Relative to its own day: the date is already named below.
                        ReminderLine(reminder: reminder, now: reminder.date)
                        Button { reminderStore.remove(reminder) } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PopoverPressStyle())
                        .help("Delete reminder")
                        .accessibilityLabel("Delete \(reminder.title)")
                    }
                }
            }
            .scrolls(above: 116)
        }
    }

    private func isPast(_ date: Date) -> Bool { date < calendar.startOfDay(for: today) }

    private func addReminder(for date: Date) {
        guard !isPast(date) else { return }
        addingReminderFor = date
    }

    private var navigationHeader: some View {
        HStack(spacing: 6) {
            Group {
                if navigation.level == .years {
                    Text(title)
                } else {
                    CalendarTitleButton(title: title) { navigation.showLargerRange() }
                    .accessibilityLabel(title)
                    .accessibilityHint(navigation.level == .days ? "Show months" : "Show years")
                    .help(navigation.level == .days ? "Choose a month; click again to choose a year" : "Choose a year")
                }
            }
            .font(.headline)
            .monospacedDigit()
            .foregroundStyle(.primary)
            .frame(height: 28)
            Spacer(minLength: 0)
            CalendarNavButton(systemName: "chevron.left", label: "Previous \(pageUnit)", shortcut: .leftArrow) {
                navigation.page(by: -1)
            }
            .disabled(navigation.pageTarget(by: -1) == nil)
            Button("Today") { navigation = CalendarNavigation(date: today, calendar: calendar) }
                .popoverActionButton()
                .buttonBorderShape(.capsule)
                .keyboardShortcut("t", modifiers: .command)
                .disabled(navigation.isShowing(today))
                .help("Go to today (⌘T)")
            CalendarNavButton(systemName: "chevron.right", label: "Next \(pageUnit)", shortcut: .rightArrow) {
                navigation.page(by: 1)
            }
            .disabled(navigation.pageTarget(by: 1) == nil)
        }
    }

    private var monthGrid: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(navigation.months, id: \.self) { month in
                CalendarSelectionButton(title: month.formatted(.dateTime.month(.abbreviated)),
                                        isSelected: calendar.isDate(month, equalTo: navigation.displayedMonth, toGranularity: .month)) {
                    navigation.chooseMonth(month)
                }
                .accessibilityLabel(month.formatted(.dateTime.month(.wide).year()))
            }
        }
    }

    private var yearGrid: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(Array(navigation.yearPage), id: \.self) { year in
                CalendarSelectionButton(title: String(year), isSelected: year == navigation.year) {
                    navigation.chooseYear(year)
                }
            }
        }
    }

    private var dayGrid: some View {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        let weekdays = Array(symbols[first...] + symbols[..<first])
        let days = Grid(horizontalSpacing: 0, verticalSpacing: Self.rowSpacing) {
            GridRow {
                ForEach(Array(weekdays.enumerated()), id: \.offset) { column, symbol in
                    Text(symbol)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(column == sundayColumn ? Color.red : Color.secondary)
                        .frame(maxWidth: .infinity)
                        .accessibilityHidden(true)
                }
            }
            ForEach(Array(navigation.weeks.enumerated()), id: \.offset) { _, week in
                GridRow {
                    ForEach(Array(week.enumerated()), id: \.offset) { column, date in
                        dayCell(date, column: column)
                    }
                }
            }
        }
        // Room for the last week's reminder dots, which sit below their day.
        .padding(.bottom, 4)
        return days
            .focusable()
            .focused($gridFocused)
            .focusEffectDisabled()
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                guard press.modifiers.isDisjoint(with: [.command, .option, .control, .shift]) else { return .ignored }
                let steps: [KeyEquivalent: Int] = [.leftArrow: -1, .rightArrow: 1, .upArrow: -7, .downArrow: 7]
                navigation.moveSelection(byDays: steps[press.key] ?? 0)
                return .handled
            }
        .overlay(alignment: .top) {
            if let hoveredDate {
                let reminders = reminderStore.reminders(on: hoveredDate)
                if !reminders.isEmpty {
                    ReminderHoverCard(date: hoveredDate, reminders: reminders)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                        .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
                        .offset(y: -8)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hoveredDate)
    }

    @ViewBuilder
    private func dayCell(_ date: Date?, column: Int) -> some View {
        if let date {
            let isToday = calendar.isDate(date, inSameDayAs: today)
            let isSelected = calendar.isDate(date, inSameDayAs: navigation.selectedDate)
            let reminders = reminderStore.reminders(on: date)
            Button { navigation.selectedDate = date } label: {
                Text("\(calendar.component(.day, from: date))")
                    .font(.callout.weight(isSelected || isToday ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? Color.white : (isToday ? .accentColor : (column == sundayColumn ? .red : .primary)))
                    .frame(width: Self.daySize, height: Self.daySize)
                    .background(isSelected ? Color.accentColor : Color.primary.opacity(hoveredCell == date ? 0.08 : 0), in: Circle())
                    .overlay(alignment: .bottom) {
                        if !reminders.isEmpty {
                            ReminderBadge(isDue: isToday && reminders.contains { !$0.isAcknowledged }, diameter: 5, isActive: isVisible)
                                .offset(y: Self.rowSpacing - 1)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PopoverPressStyle())
            .simultaneousGesture(TapGesture(count: 2).onEnded { addReminder(for: date) })
            .contextMenu { Button("Add Reminder…") { addReminder(for: date) }.disabled(isPast(date)) }
            .accessibilityLabel(accessibilityLabel(for: date, reminderCount: reminders.count))
            .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            .accessibilityAction(named: "Add Reminder") { addReminder(for: date) }
            .onHover { hovering in
                hoveredCell = hovering ? date : (hoveredCell == date ? nil : hoveredCell)
                hoverTask?.cancel()
                hoveredDate = nil
                guard hovering, !reminders.isEmpty else { return }
                hoverTask = Task {
                    try? await Task.sleep(nanoseconds: 220_000_000)
                    guard !Task.isCancelled else { return }
                    hoveredDate = date
                }
            }
        } else {
            Color.clear.frame(height: Self.daySize).frame(maxWidth: .infinity)
        }
    }

    private var sundayColumn: Int { (1 - calendar.firstWeekday + 7) % 7 }

    private func clearHover() {
        hoverTask?.cancel()
        hoveredDate = nil
        hoveredCell = nil
    }

    private func accessibilityLabel(for date: Date, reminderCount: Int) -> String {
        var parts = [date.formatted(date: .complete, time: .omitted)]
        if calendar.isDate(date, inSameDayAs: today) { parts.append("today") }
        if reminderCount > 0 { parts.append(reminderCount == 1 ? "1 reminder" : "\(reminderCount) reminders") }
        return parts.joined(separator: ", ")
    }
}

private struct CalendarNavButton: View {
    let systemName: String
    let label: String
    let shortcut: KeyEquivalent
    let action: () -> Void

    var body: some View {
        PopoverIconButton(systemName: systemName, action: action)
            .keyboardShortcut(shortcut, modifiers: .command)
            .help("\(label) (⌘\(shortcut == .leftArrow ? "←" : "→"))")
            .accessibilityLabel(label)
    }
}

/// The month or year title, with a chevron and hover fill to show it opens the wider range.
private struct CalendarTitleButton: View {
    let title: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(Color.primary.opacity(isHovered ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        // Cancels the hover fill's inset so the title lines up with the content edge.
        .padding(.leading, -8)
    }
}

private struct CalendarSelectionButton: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                .monospacedDigit()
                // Filled like the selected day: accent text on an accent wash was unreadable in Dark mode.
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(isSelected ? Color.accentColor : Color.primary.opacity(isHovered ? 0.08 : 0.025),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.primary.opacity(isSelected ? 0 : 0.05)))
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(PopoverPressStyle())
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

private struct ReminderHoverCard: View {
    let date: Date
    let reminders: [Reminder]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(date, format: .dateTime.month(.abbreviated).day().year())
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(reminders.sorted { $0.date < $1.date }) { reminder in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(reminder.date, format: .dateTime.hour().minute())
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text(reminder.title)
                        .font(.callout)
                        .strikethrough(reminder.isAcknowledged)
                }
            }
        }
        .padding(12)
        .frame(minWidth: 180, alignment: .leading)
    }
}
