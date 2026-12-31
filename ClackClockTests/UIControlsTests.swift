import XCTest
import SwiftUI
@testable import ClackClock

/// Presses real SwiftUI controls through the in-process accessibility tree —
/// the same elements VoiceOver drives — so buttons are exercised end to end
/// (label → action → model) without needing Screen Recording or Accessibility
/// permission for an external UI-test runner.
@MainActor
final class UIControlsTests: XCTestCase {
    private var defaults: UserDefaults!
    private var settings: AppSettings!
    private var store: ReminderStore!

    override func setUp() async throws {
        defaults = isolatedDefaults()
        settings = AppSettings(defaults: defaults)
        store = ReminderStore(defaults: defaults)
    }

    // MARK: Timer

    func testTimerStartPauseResumeReset() throws {
        let timer = CountdownTimer(playCompletionSound: {})
        let ui = HostedView(CountdownTimerView(timerModel: timer, settings: settings))

        try ui.press("Start Timer")
        XCTAssertTrue(timer.isRunning)
        XCTAssertEqual(timer.remainingSeconds, 300)
        let end = try XCTUnwrap(timer.endDate).formatted(date: .omitted, time: .shortened)
        XCTAssertTrue(ui.has("Ends at \(end)"))

        try ui.press("Pause")
        XCTAssertFalse(timer.isRunning)
        XCTAssertTrue(ui.has("Paused"))

        try ui.press("Resume")
        XCTAssertTrue(timer.isRunning)

        try ui.press("Reset")
        XCTAssertFalse(timer.isRunning)
        XCTAssertEqual(timer.remainingSeconds, 0)
        XCTAssertTrue(ui.has("Start Timer"), "Reset returns to the duration picker")
    }

    func testTimerStartIsDisabledAtZeroAndWheelsAdjustWithinRange() throws {
        let timer = CountdownTimer(playCompletionSound: {})
        timer.inputMinutes = 0
        let ui = HostedView(CountdownTimerView(timerModel: timer, settings: settings))
        XCTAssertFalse(try ui.element("Start Timer").isEnabled)

        try ui.element("Seconds").increment()
        ui.settle()
        XCTAssertEqual(timer.inputSeconds, 1)
        XCTAssertTrue(try ui.element("Start Timer").isEnabled)

        try ui.element("Hours").decrement()
        ui.settle()
        XCTAssertEqual(timer.inputHours, 0, "Clamped at the bottom of the reel")
        timer.inputMinutes = 59
        ui.settle()
        try ui.element("Minutes").increment()
        ui.settle()
        XCTAssertEqual(timer.inputMinutes, 59, "Clamped at the top of the reel")
    }

    func testFinishedTimerRingsOnceAndDoneReturnsToPicker() throws {
        var rings = 0
        let timer = CountdownTimer(playCompletionSound: { rings += 1 })
        timer.inputMinutes = 0
        timer.inputSeconds = 1
        let ui = HostedView(CountdownTimerView(timerModel: timer, settings: settings))
        try ui.press("Start Timer")
        RunLoop.main.run(until: Date().addingTimeInterval(1.4))
        ui.settle()
        XCTAssertTrue(timer.isFinished)
        XCTAssertEqual(rings, 1)
        XCTAssertTrue(ui.has("Time’s up"))

        try ui.press("Done")
        XCTAssertFalse(timer.isFinished)
        XCTAssertTrue(ui.has("Start Timer"))
        XCTAssertEqual(rings, 1)
    }

    func testTimerPresetsAndRepeat() throws {
        let timer = CountdownTimer(playCompletionSound: {})
        let ui = HostedView(CountdownTimerView(timerModel: timer, settings: settings))
        try ui.press("1 hr")
        XCTAssertEqual(timer.inputDuration, 3600)
        try ui.press("15 min")
        XCTAssertEqual(timer.inputDuration, 900)

        timer.inputMinutes = 0
        timer.inputSeconds = 1
        try ui.press("Start Timer")
        RunLoop.main.run(until: Date().addingTimeInterval(1.4))
        ui.settle()
        try ui.press("Repeat")
        XCTAssertTrue(timer.isRunning)
        XCTAssertFalse(timer.isFinished)
        timer.reset()
    }

    func testTypedDigitsBuildANumberAndStartOverWhenOutOfRangeOrLate() {
        XCTAssertEqual(TimeWheelReel.typed(2, after: nil, in: 0...59), 2)
        XCTAssertEqual(TimeWheelReel.typed(5, after: 2, in: 0...59), 25)
        XCTAssertEqual(TimeWheelReel.typed(7, after: 25, in: 0...59), 7)
        XCTAssertEqual(TimeWheelReel.typed(9, after: 2, in: 0...23), 9)
    }

    // MARK: Stopwatch

    func testStopwatchStartPauseResumeReset() throws {
        let stopwatch = Stopwatch()
        let ui = HostedView(StopwatchView(stopwatch: stopwatch, settings: settings))
        XCTAssertFalse(try ui.element("Reset").isEnabled, "Nothing to reset yet")

        try ui.press("Start")
        XCTAssertTrue(stopwatch.isRunning)
        XCTAssertFalse(ui.has("Reset"), "A running stopwatch offers Lap, so a stray click can't wipe it")
        try ui.press("Lap")
        try ui.press("Lap")
        XCTAssertEqual(stopwatch.laps.count, 2)
        XCTAssertLessThan(stopwatch.laps[0], stopwatch.laps[1])
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))

        try ui.press("Pause")
        XCTAssertFalse(stopwatch.isRunning)
        XCTAssertTrue(stopwatch.centiseconds > 0 || stopwatch.elapsedSeconds > 0)
        XCTAssertTrue(ui.has("Resume"))

        try ui.press("Resume")
        XCTAssertTrue(stopwatch.isRunning)

        try ui.press("Pause")
        try ui.press("Reset")
        XCTAssertTrue(stopwatch.laps.isEmpty)
        XCTAssertFalse(stopwatch.isRunning)
        XCTAssertEqual(stopwatch.elapsedSeconds, 0)
        XCTAssertEqual(stopwatch.centiseconds, 0)
        XCTAssertTrue(ui.has("Start"))
    }

    // MARK: Popover

    private func popover(date: Date = Date(), notifications: ReminderNotifications? = nil) -> (HostedView<PopoverClockView>, PopoverPresentation) {
        let timeProvider = TimeProvider()
        let timer = CountdownTimer(playCompletionSound: {})
        let stopwatch = Stopwatch()
        let presentation = PopoverPresentation(timeProvider: timeProvider, timerModel: timer, stopwatch: stopwatch, date: date,
                                               now: { date })
        presentation.setPresented(true, timeProvider: timeProvider, date: date)
        let view = PopoverClockView(timeProvider: timeProvider, settings: settings, reminderStore: store,
                                    reminderNotifications: notifications ?? ReminderNotifications(store: store, settings: settings),
                                    timerModel: timer, stopwatch: stopwatch, presentation: presentation)
        return (HostedView(view), presentation)
    }

    /// A reminder missed while away is listed in the menu bar popover with a
    /// Dismiss button, and isn't repeated under "Due Today".
    func testPopoverListsMissedRemindersWithDismissInsteadOfDueToday() throws {
        let now = Date().addingTimeInterval(30)
        store.add(title: "Team meeting", date: now)
        store.add(title: "Later today", date: now.addingTimeInterval(60))
        let meeting = store.reminders[0]
        let notifications = ReminderNotifications(store: store, settings: settings)
        defer { notifications.stopAlarm() }
        notifications.setUserAway(true)
        notifications.ringDueReminders(now: now)
        notifications.setUserAway(false)

        let (ui, _) = popover(date: now, notifications: notifications)
        XCTAssertTrue(ui.has("Missed"))
        XCTAssertFalse(ui.has("Acknowledge Team meeting"), "Listed once, under Missed")
        try ui.press("Dismiss Team meeting")
        XCTAssertFalse(store.reminders.contains { $0.id == meeting.id })
        XCTAssertTrue(notifications.missedIDs.isEmpty)
    }

    /// World clocks sit between the local time and the calendar, in the order they were added.
    func testPopoverListsItsWorldClocksUnderTheLocalTime() throws {
        let zones = ["Asia/Tokyo", "Europe/Paris", "America/New_York", "UTC", "Asia/Kolkata"]
        zones.forEach { settings.addWorldClock(timezoneID: $0) }
        settings.worldClocks[1].showsInPopover = false
        let (ui, _) = popover()
        func listed() -> [String] {
            ui.elements().map(\.label).filter { label in settings.worldClocks.contains { label.hasPrefix("\($0.displayName): ") } }
                .map { String($0.prefix { $0 != ":" }) }
        }
        XCTAssertEqual(listed(), ["Tokyo", "New York", "UTC", "Kolkata"], ui.dump())
        let labels = ui.elements().map(\.label)
        let last = try XCTUnwrap(labels.lastIndex { $0.hasPrefix("Kolkata: ") })
        XCTAssertLessThan(last, try XCTUnwrap(labels.firstIndex(of: "Next month")))

        settings.worldClocks[1].showsInPopover = true
        ui.settle()
        XCTAssertEqual(listed(), ["Tokyo", "Paris", "New York", "UTC", "Kolkata"])

        for index in settings.worldClocks.indices { settings.worldClocks[index].showsInPopover = false }
        ui.settle()
        XCTAssertEqual(listed(), [])
    }

    func testPopoverTabsSwitchTools() throws {
        let (ui, presentation) = popover()
        try ui.press("Timer")
        XCTAssertEqual(presentation.selectedTab, .timer)
        XCTAssertTrue(ui.has("Start Timer"))

        try ui.press("Stopwatch")
        XCTAssertEqual(presentation.selectedTab, .stopwatch)
        XCTAssertTrue(ui.has("Start"))

        try ui.press("Calendar")
        XCTAssertEqual(presentation.selectedTab, .calendar)
        XCTAssertTrue(ui.has("Add Reminder"))
    }

    func testCalendarPagesMonthsAndDrillsThroughMonthsAndYears() throws {
        let calendar = Calendar.current
        let date = calendar.date(from: DateComponents(year: 2026, month: 10, day: 21))!
        let (ui, presentation) = popover(date: date)

        try ui.press("Next month")
        XCTAssertEqual(calendar.component(.month, from: presentation.calendarNavigation.displayedMonth), 11)
        try ui.press("Previous month")
        try ui.press("Previous month")
        XCTAssertEqual(calendar.component(.month, from: presentation.calendarNavigation.displayedMonth), 9)

        let monthTitle = presentation.calendarNavigation.displayedMonth.formatted(.dateTime.month(.wide).year())
        try ui.press(monthTitle)
        XCTAssertEqual(presentation.calendarNavigation.level, .months)
        let march = calendar.date(from: DateComponents(year: 2026, month: 3, day: 1))!
        try ui.press(march.formatted(.dateTime.month(.wide).year()))
        XCTAssertEqual(presentation.calendarNavigation.level, .days)
        XCTAssertEqual(calendar.component(.month, from: presentation.calendarNavigation.displayedMonth), 3)

        try ui.press(march.formatted(.dateTime.month(.wide).year()))
        try ui.press("2026")
        XCTAssertEqual(presentation.calendarNavigation.level, .years)
        try ui.press("Next 12 years")
        try ui.press("2031")
        XCTAssertEqual(presentation.calendarNavigation.level, .months)
        XCTAssertEqual(presentation.calendarNavigation.year, 2031)
    }

    func testSelectingADayThenAddingAReminderSavesIt() throws {
        let calendar = Calendar.current
        let today = Date()
        let (ui, presentation) = popover(date: today)
        let target = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: today))!
        if !calendar.isDate(target, equalTo: today, toGranularity: .month) { try ui.press("Next month") }

        try ui.pressFirst { $0.role == "AXButton" && $0.label.hasPrefix(target.formatted(date: .complete, time: .omitted)) }
        XCTAssertTrue(calendar.isDate(presentation.calendarNavigation.selectedDate, inSameDayAs: target))

        try ui.press("Add Reminder")
        XCTAssertTrue(ui.has("New Reminder"))
        try ui.press("Cancel")
        XCTAssertFalse(ui.has("New Reminder"))
        XCTAssertTrue(store.reminders.isEmpty)

        try ui.press("Add Reminder")
        XCTAssertFalse(try ui.element("Add Reminder").isEnabled, "Saving needs a title")
        try ui.type("Water the plants", intoFieldWithPlaceholder: "What would you like to remember?")
        try ui.press("Add Reminder")
        XCTAssertEqual(store.reminders.map(\.title), ["Water the plants"])
        XCTAssertTrue(calendar.isDate(try XCTUnwrap(store.reminders.first).date, inSameDayAs: target))
        XCTAssertFalse(ui.has("New Reminder"), "The form closes after saving")
    }

    /// Another day's reminders were visible only while hovering, with no way to delete one.
    func testSelectedDayListsItsRemindersWithDelete() throws {
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date()))!
        store.add(title: "Pick up parcel", date: tomorrow.addingTimeInterval(36_000))
        let (ui, _) = popover(date: tomorrow.addingTimeInterval(-1))
        XCTAssertFalse(ui.has("Delete Pick up parcel"))
        if !calendar.isDate(tomorrow, equalTo: tomorrow.addingTimeInterval(-1), toGranularity: .month) { try ui.press("Next month") }
        try ui.pressFirst { $0.role == "AXButton" && $0.label.hasPrefix(tomorrow.formatted(date: .complete, time: .omitted)) }
        try ui.press("Delete Pick up parcel")
        XCTAssertTrue(store.reminders.isEmpty)
    }

    func testTodayReturnsFromAnotherMonthAndPastDaysTakeNoReminders() throws {
        let calendar = Calendar.current
        let (ui, presentation) = popover()
        XCTAssertFalse(try ui.element("Today").isEnabled)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: Date()))!
        if !calendar.isDate(yesterday, equalTo: Date(), toGranularity: .month) { try ui.press("Previous month") }
        try ui.pressFirst { $0.role == "AXButton" && $0.label.hasPrefix(yesterday.formatted(date: .complete, time: .omitted)) }
        XCTAssertFalse(try ui.element("Add Reminder").isEnabled)
        try ui.press("Previous month")
        try ui.press("Today")
        XCTAssertTrue(presentation.calendarNavigation.isShowing(Date()))
        XCTAssertTrue(try ui.element("Add Reminder").isEnabled)
    }

    func testNewReminderStartsAtATimeStillToCome() throws {
        let calendar = Calendar.current
        func at(_ hour: Int, _ minute: Int, day: Int = 21) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute))!
        }
        XCTAssertEqual(AddReminderView.defaultTime(for: at(0, 0), now: at(14, 20)), at(15, 0))
        XCTAssertEqual(AddReminderView.defaultTime(for: at(0, 0), now: at(23, 20)), at(23, 59))
        XCTAssertEqual(AddReminderView.defaultTime(for: at(0, 0, day: 22), now: at(14, 20)), at(9, 0, day: 22))
    }

    func testPopoverGearOpensSettings() throws {
        var opened = 0
        let timer = CountdownTimer(playCompletionSound: {})
        let timeProvider = TimeProvider()
        let stopwatch = Stopwatch()
        let ui = HostedView(PopoverClockView(
            timeProvider: timeProvider, settings: settings, reminderStore: store,
            reminderNotifications: ReminderNotifications(store: store, settings: settings), timerModel: timer, stopwatch: stopwatch,
            presentation: PopoverPresentation(timeProvider: timeProvider, timerModel: timer, stopwatch: stopwatch),
            openSettings: { opened += 1 }))
        try ui.press("Settings")
        XCTAssertEqual(opened, 1)
    }

    func testDueTodayBannerAcknowledgesAReminder() throws {
        store.add(title: "Stretch", date: Date())
        let (ui, _) = popover()
        try ui.press("Acknowledge Stretch")
        XCTAssertEqual(store.reminders.first?.isAcknowledged, true)
        XCTAssertFalse(ui.has("Due Today"))
    }

    func testReminderBannerDismissesAndSilences() throws {
        let reminder = Reminder(date: Date(), title: "Stand up")
        var dismissed: [UUID] = []
        var silenced = 0
        let ui = HostedView(ReminderBannerStack(reminders: [reminder],
                                                onDismiss: { dismissed.append($0.id) },
                                                onSilence: { silenced += 1 }))
        try ui.press("Dismiss Stand up")
        XCTAssertEqual(dismissed, [reminder.id])
        XCTAssertEqual(silenced, 0, "Dismiss mustn't also count as a click on the body")
        try ui.press("Stand up, reminder")
        XCTAssertEqual(silenced, 1)
    }

    func testFinishedTimerBannerDismissesTheTimer() throws {
        var done = 0
        let ui = HostedView(ReminderBannerStack(reminders: [], finishedTimer: "5 min", onDismiss: { _ in }, onSilence: {},
                                                onTimerDone: { done += 1 }))
        try ui.press("Dismiss Time’s up")
        XCTAssertEqual(done, 1)
    }

    // MARK: Settings

    private func settingsUI() -> HostedView<some View> {
        let notifications = ReminderNotifications(store: store, settings: settings)
        return HostedView(SettingsView(reminderNotifications: notifications).environmentObject(settings))
    }

    func testSettingsGeneralControls() throws {
        let ui = settingsUI()
        XCTAssertFalse(ui.has("Show widget"), "The widget switch lives with the widget's options")
        XCTAssertTrue(try ui.element("Preview notification sound").isEnabled,
                      "The Default sound (system alert) can be previewed too")
    }

    func testSettingsAppearanceControls() throws {
        let ui = settingsUI()
        try ui.press("Appearance")
        try ui.press("Dark")
        XCTAssertEqual(settings.theme, .dark)
        try ui.press("Light")
        XCTAssertEqual(settings.theme, .light)
        for style in MeridiemStyle.allCases {
            try ui.press(style.label)
            XCTAssertEqual(settings.meridiemStyle, style)
        }
        for display in MenuBarDisplay.allCases {
            try ui.press(display.label)
            XCTAssertEqual(settings.menuBarDisplay, display)
        }
        for format in TimeFormat.allCases {
            try ui.press(format.label)
            XCTAssertEqual(settings.timeFormat, format)
        }
        XCTAssertFalse(try ui.element(MeridiemStyle.icon.label).isEnabled, "24-hour clocks show no AM/PM to style")
    }

    /// A menu covered the very preview it drove and spilled outside Settings;
    /// the font grid stays in the window and its tiles are real buttons.
    func testFontGridPicksAFontByItsTile() throws {
        let ui = settingsUI()
        try ui.press("Appearance")
        try ui.press("Rock Font")
        XCTAssertEqual(settings.widgetFont.label, "Rock Font")
        try ui.press("Dynamix")
        XCTAssertEqual(settings.widgetFont.label, "Dynamix")
    }

    /// Moving through the open sound list (pointer or arrow keys) plays each
    /// sound; merely opening the list — which highlights the current choice —
    /// must stay silent, and nothing is chosen until an item is picked.
    func testSoundListPreviewsEachHighlightedSoundButNotTheOneItOpensOn() throws {
        let menu = SoundPopUpPicker.makeMenu()
        XCTAssertEqual(menu.items.map(\.title), ReminderSound.all.map(\.label))
        let glass = try XCTUnwrap(menu.items.first { $0.title == "Glass" })
        let ping = try XCTUnwrap(menu.items.first { $0.title == "Ping" })

        var selection = ReminderSound.byID("Glass.aiff")
        var played: [String] = []
        let coordinator = SoundPopUpPicker.Coordinator(SoundPopUpPicker(
            selection: Binding(get: { selection }, set: { selection = $0 }),
            onPreview: { played.append($0.label) }
        ))
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.menu = menu
        button.select(glass)
        coordinator.button = button

        coordinator.menuWillOpen(menu)
        coordinator.menu(menu, willHighlight: glass)
        XCTAssertEqual(played, [], "Opening the list highlights the current sound without playing it")
        coordinator.menu(menu, willHighlight: ping)
        coordinator.menu(menu, willHighlight: nil)
        coordinator.menu(menu, willHighlight: glass)
        XCTAssertEqual(played, ["Ping", "Glass"])
        XCTAssertEqual(selection.label, "Glass", "Previewing doesn't choose")

        button.select(ping)
        coordinator.picked(button)
        XCTAssertEqual(selection.label, "Ping")
    }

    func testMissedReminderPopUpDismissesTheReminderOnItsRow() throws {
        let meeting = Reminder(date: Date(), title: "Team meeting")
        let gym = Reminder(date: Date(), title: "Gym")
        var dismissed: [String] = []
        let ui = HostedView(MissedRemindersView(reminders: [meeting, gym]) { dismissed.append($0.title) })
        XCTAssertTrue(ui.has("Missed Reminders"))
        try ui.press("Dismiss Gym")
        XCTAssertEqual(dismissed, ["Gym"])
    }

    func testFontGridArrowKeysMoveByTileAndRowWithoutLeavingTheList() {
        let count = 10, columns = 3
        XCTAssertEqual(FontGridPicker.moved(from: 4, by: .rightArrow, count: count, columns: columns), 5)
        XCTAssertEqual(FontGridPicker.moved(from: 4, by: .leftArrow, count: count, columns: columns), 3)
        XCTAssertEqual(FontGridPicker.moved(from: 4, by: .downArrow, count: count, columns: columns), 7)
        XCTAssertEqual(FontGridPicker.moved(from: 4, by: .upArrow, count: count, columns: columns), 1)
        XCTAssertEqual(FontGridPicker.moved(from: 1, by: .upArrow, count: count, columns: columns), 1)
        XCTAssertEqual(FontGridPicker.moved(from: 0, by: .leftArrow, count: count, columns: columns), 0)
        XCTAssertEqual(FontGridPicker.moved(from: 8, by: .downArrow, count: count, columns: columns), 9,
                       "Down from a row above a short last row lands on the last tile")
        XCTAssertEqual(FontGridPicker.moved(from: 9, by: .rightArrow, count: count, columns: columns), 9)
    }

    func testSettingsDesktopClockControls() throws {
        let ui = settingsUI()
        try ui.press("Desktop Clock")
        let overlay = settings.showDesktopOverlay
        try ui.press("Show widget")
        XCTAssertEqual(settings.showDesktopOverlay, !overlay)
        try ui.press("Show widget")
        XCTAssertEqual(settings.showDesktopOverlay, overlay)
        for size in OverlaySize.allCases {
            try ui.press(size.label)
            XCTAssertEqual(settings.overlaySize, size)
        }
        let showDate = settings.showDateOnOverlay
        try ui.press("Show date")
        XCTAssertEqual(settings.showDateOnOverlay, !showDate)
        for style in WidgetColorStyle.allCases {
            try ui.press(style.label)
            XCTAssertEqual(settings.widgetColorStyle, style)
        }
        try ui.press(WidgetColorStyle.full.label)
        for tint in CardTint.allCases.reversed() {
            try ui.press("\(tint.label) cards")
            XCTAssertEqual(settings.cardTint, tint)
        }
        let frosted = settings.frostedCards
        try ui.press("Frosted glass")
        XCTAssertEqual(settings.frostedCards, !frosted)

        settings.fillScreen = false
        ui.settle()
        try ui.press("Float across screen")
        XCTAssertTrue(settings.floatAcrossScreen)
        try ui.press("Fill screen")
        XCTAssertTrue(settings.fillScreen)
        XCTAssertFalse(settings.floatAcrossScreen, "Fill screen turns floating off")
        XCTAssertFalse(try ui.element("Float across screen").isEnabled)
        XCTAssertTrue(ui.has("Fill screen sizes the clock to your screen."), "Size says why it no longer applies")
    }

    func testSettingsWorldClockCardControls() throws {
        settings.addWorldClock(timezoneID: "Asia/Tokyo")
        let ui = settingsUI()
        try ui.press("World Clocks")
        XCTAssertTrue(ui.has("1 of \(WorldClock.maxCount) clocks"))

        XCTAssertFalse(try ui.element("Size").isEnabled, "Only a widget has a size")
        for (label, shows) in [("Show in pop-up", \WorldClock.showsInPopover), ("Show in menu bar", \.showsInMenuBar),
                               ("Show as widget", \.showsAsWidget)] {
            let before = settings.worldClocks[0]
            try ui.press(label)
            var expected = before
            expected[keyPath: shows].toggle()
            XCTAssertEqual(settings.worldClocks[0], expected, "\(label) changes only itself")
        }
        XCTAssertTrue(try ui.element("Size").isEnabled)
        try ui.type("HQ", intoFieldWithPlaceholder: "Tokyo")
        XCTAssertEqual(settings.worldClocks.first?.customLabel, "HQ")

        try ui.press("Remove HQ clock")
        XCTAssertTrue(settings.worldClocks.isEmpty)
        XCTAssertTrue(ui.has("No World Clocks"))
    }

    func testSettingsAddClockDisabledAtLimit() throws {
        for _ in 0..<WorldClock.maxCount { settings.addWorldClock(timezoneID: "UTC") }
        let ui = settingsUI()
        try ui.press("World Clocks")
        XCTAssertFalse(try ui.element("Add Clock").isEnabled)
    }
}

// MARK: - Harness

final class WhatsNewTests: XCTestCase {
    /// The markup mishorastudio.com publishes, with what `sanitizeHtml` escapes.
    private let feed = """
    <h3>What's new in ClackClock 1.4.0</h3>
    <ul>
    <li><b>Laps &amp; timers</b> — Press ⌘L to record a lap.</li>
    <li>Plain line — no title.</li>
    <li> </li>
    </ul>
    """

    func testNotesShowOnceAfterTheUpdateThatBroughtThem() {
        let defaults = isolatedDefaults()
        let old = WhatsNew(defaults: defaults, version: "1.3.0")
        XCTAssertTrue(old.lines.isEmpty, "a fresh install has nothing new to its user")

        old.save(html: feed, for: "1.4.0")
        XCTAssertTrue(WhatsNew(defaults: defaults, version: "1.3.0").lines.isEmpty, "downloaded but not installed yet")

        let updated = WhatsNew(defaults: defaults, version: "1.4.0")
        XCTAssertEqual(updated.lines, [
            .init(title: "Laps & timers", text: "Press ⌘L to record a lap."),
            .init(title: nil, text: "Plain line — no title.")
        ])
        updated.dismiss()
        XCTAssertTrue(updated.lines.isEmpty)
        XCTAssertTrue(WhatsNew(defaults: defaults, version: "1.4.0").lines.isEmpty, "Got It is for good")
    }

    @MainActor
    func testPopoverShowsTheNotesUntilGotIt() throws {
        let defaults = isolatedDefaults()
        WhatsNew(defaults: defaults, version: "1.3.0").save(html: feed, for: "1.4.0")
        let timeProvider = TimeProvider(), timer = CountdownTimer(playCompletionSound: {}), stopwatch = Stopwatch()
        let settings = AppSettings(defaults: defaults), store = ReminderStore(defaults: defaults)
        let ui = HostedView(PopoverClockView(
            timeProvider: timeProvider, settings: settings, reminderStore: store,
            reminderNotifications: ReminderNotifications(store: store, settings: settings),
            timerModel: timer, stopwatch: stopwatch,
            presentation: PopoverPresentation(timeProvider: timeProvider, timerModel: timer, stopwatch: stopwatch),
            whatsNew: WhatsNew(defaults: defaults, version: "1.4.0")
        ), size: NSSize(width: PopoverClockView.width, height: 760))
        XCTAssertTrue(ui.has("What’s New in ClackClock 1.4.0"), ui.dump())
        // SNAPSHOT
        try ui.press("Dismiss what’s new")
        XCTAssertFalse(ui.has("What’s New in ClackClock 1.4.0"))
    }

    func testNotesWithoutAListStillShow() {
        XCTAssertEqual(WhatsNew.lines(inHTML: "<p>One.</p><p>Two.</p>").map(\.text), ["One.", "Two."])
        XCTAssertEqual(WhatsNew.lines(inHTML: "Just text").map(\.text), ["Just text"])
        XCTAssertEqual(WhatsNew.lines(inHTML: ""), [])
    }

    func testAnUpdateWaitsForAStopwatchInUse() {
        let stopwatch = Stopwatch()
        XCTAssertFalse(stopwatch.isInUse)
        stopwatch.start()
        XCTAssertTrue(stopwatch.isInUse)
        Thread.sleep(forTimeInterval: 0.02)
        stopwatch.stop()
        XCTAssertTrue(stopwatch.isInUse, "a paused time would be lost")
        stopwatch.reset()
        XCTAssertFalse(stopwatch.isInUse)
    }
}

@MainActor
final class HostedView<Content: View> {
    let window: NSWindow
    let hosting: NSHostingView<Content>

    init(_ content: Content, size: NSSize = NSSize(width: 720, height: 1000)) {
        // What VoiceOver flips on; SwiftUI only vends its tree to an assistive client.
        NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
        hosting = NSHostingView(rootView: content)
        window = KeyableWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        // SwiftUI only builds its accessibility tree for a window that's on screen.
        window.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
        window.orderFrontRegardless()
        settle()
    }

    deinit {
        MainActor.assumeIsolated { window.orderOut(nil) }
    }

    func settle() {
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        hosting.layoutSubtreeIfNeeded()
    }

    func elements() -> [AXNode] {
        var result: [AXNode] = []
        func walk(_ node: AXNode, depth: Int) {
            guard depth < 60 else { return }
            result.append(node)
            node.children.forEach { walk($0, depth: depth + 1) }
        }
        // SwiftUI materialises its accessibility nodes lazily; a hit test wakes the tree.
        _ = hosting.accessibilityHitTest(window.convertPoint(toScreen: NSPoint(x: hosting.bounds.midX, y: hosting.bounds.midY)))
        walk(AXNode(hosting), depth: 0)
        return result
    }

    func dump() -> String {
        elements().map { "\($0.role) | \($0.label) | \($0.title) | enabled=\($0.isEnabled)" }.joined(separator: "\n")
    }

    func element(where predicate: (AXNode) -> Bool, description: String,
                 file: StaticString = #filePath, line: UInt = #line) throws -> AXNode {
        try XCTUnwrap(elements().first(where: predicate), "No accessibility element \(description).\n\(dump())", file: file, line: line)
    }

    func element(_ label: String, file: StaticString = #filePath, line: UInt = #line) throws -> AXNode {
        try element(where: { $0.label == label || $0.title == label }, description: "labelled “\(label)”", file: file, line: line)
    }

    func has(_ label: String) -> Bool {
        elements().contains { $0.label == label || $0.title == label || ($0.value as? String) == label }
    }

    func press(_ label: String, file: StaticString = #filePath, line: UInt = #line) throws {
        try press(element(label, file: file, line: line), name: label, file: file, line: line)
    }

    func pressFirst(where predicate: (AXNode) -> Bool, file: StaticString = #filePath, line: UInt = #line) throws {
        let target = try element(where: predicate, description: "matching predicate", file: file, line: line)
        try press(target, name: target.label, file: file, line: line)
    }

    private func press(_ target: AXNode, name: String, file: StaticString, line: UInt) throws {
        XCTAssertTrue(target.isEnabled, "“\(name)” is disabled", file: file, line: line)
        let accepted = target.press()
        // AppKit's segmented-control segments act on the press but report `false`;
        // callers assert the resulting state for those instead.
        if target.role == "AXButton" || target.role == "AXCheckBox" {
            XCTAssertTrue(accepted, "“\(name)” didn't accept a press", file: file, line: line)
        }
        settle()
    }

    /// Types like a keyboard would — through the field editor — because setting a
    /// SwiftUI TextField's accessibility value doesn't reach its binding.
    func type(_ text: String, intoFieldWithPlaceholder placeholder: String,
              file: StaticString = #filePath, line: UInt = #line) throws {
        func fields(in view: NSView) -> [NSTextField] {
            ((view as? NSTextField).map { [$0] } ?? []) + view.subviews.flatMap(fields)
        }
        let field = try XCTUnwrap(fields(in: hosting).first { $0.placeholderString == placeholder },
                                  "No text field with placeholder “\(placeholder)”", file: file, line: line)
        XCTAssertTrue(window.makeFirstResponder(field), file: file, line: line)
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView, file: file, line: line)
        editor.selectAll(nil)
        editor.insertText(text, replacementRange: editor.selectedRange())
        settle()
    }
}

/// Lets an off-screen test window hold a first responder, so text fields can be typed into.
private final class KeyableWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

/// SwiftUI's accessibility nodes implement AppKit's accessibility methods without
/// formally conforming to `NSAccessibilityProtocol`, so they're driven dynamically.
struct AXNode {
    let object: AnyObject
    init(_ object: AnyObject) { self.object = object }

    var role: String { (object.accessibilityRole?() ?? nil)?.rawValue ?? "?" }
    var label: String { (object.accessibilityLabel?() ?? nil) ?? "" }
    var title: String { (object.accessibilityTitle?() ?? nil) ?? "" }
    var value: Any? { object.accessibilityValue?() ?? nil }
    var isEnabled: Bool { object.isAccessibilityEnabled?() ?? false }
    var children: [AXNode] { ((object.accessibilityChildren?() ?? nil) ?? []).map { AXNode($0 as AnyObject) } }
    func press() -> Bool { object.accessibilityPerformPress?() ?? false }
    func increment() { _ = object.accessibilityPerformIncrement?() }
    func decrement() { _ = object.accessibilityPerformDecrement?() }
}

func isolatedDefaults() -> UserDefaults {
    let suite = "UIControlsTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    return defaults
}
