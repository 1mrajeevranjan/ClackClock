import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let timeProvider = TimeProvider()
    let settings = AppSettings()
    let reminderStore = ReminderStore()
    let timerModel = CountdownTimer()
    let stopwatch = Stopwatch()

    private var statusItemController: StatusItemController?
    private var overlayWindowController: OverlayWindowController?
    private var worldClocksCoordinator: WorldClocksCoordinator?
    private var reminderBanner: ReminderBannerController?
    private var focusReturn: FocusReturn?
    private let whatsNew = WhatsNew()
    private var updateController: UpdateController?
    lazy var reminderNotifications = ReminderNotifications(store: reminderStore, settings: settings)
    private lazy var settingsWindowController = SettingsWindowController(settings: settings, reminderNotifications: reminderNotifications)

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Unit tests must not change the real user's pending alerts or request permission.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            reminderNotifications.start()
            settings.syncLaunchAtLogin()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        WidgetFont.registerAll()
        focusReturn = FocusReturn()
        statusItemController = StatusItemController(timeProvider: timeProvider, settings: settings, reminderStore: reminderStore,
                                                    notifications: reminderNotifications,
                                                    timerModel: timerModel, stopwatch: stopwatch, whatsNew: whatsNew) { [weak self] in
            self?.settingsWindowController.show()
        }
        overlayWindowController = OverlayWindowController(timeProvider: timeProvider, settings: settings, reminderStore: reminderStore,
                                                          notifications: reminderNotifications) { [weak self] in
            self?.settingsWindowController.show()
        }
        worldClocksCoordinator = WorldClocksCoordinator(timeProvider: timeProvider, settings: settings) { [weak self] in
            self?.settingsWindowController.show()
        }
        reminderBanner = ReminderBannerController(notifications: reminderNotifications, store: reminderStore, timerModel: timerModel)
        updateController = UpdateController(whatsNew: whatsNew) { [weak self] in self?.canRelaunch ?? false }
    }

    /// Nothing a relaunch would lose or close: timers live in memory only.
    private var canRelaunch: Bool {
        timerModel.remainingSeconds == 0 && !timerModel.isFinished && !stopwatch.isInUse
            && !reminderNotifications.isRinging && !FocusReturn.hasOpenWindow(NSApp.windows)
    }
}

/// Gives focus back to the app the user came from once ClackClock's last
/// window or popover closes. macOS doesn't: a menu bar app stays frontmost
/// with nothing on screen, so Finder (or whatever was in front) keeps its
/// inactive look — greyed status and path bars — and ignores its shortcuts
/// until it's clicked.
@MainActor
final class FocusReturn {
    /// Clicking another app also closes a popover, and that app needs a moment
    /// to come to the front. Checking sooner still sees ClackClock there and
    /// takes focus away from the app the user just picked.
    private nonisolated static let settleDelay: TimeInterval = 0.15

    private var previousApp: NSRunningApplication?

    init() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                if app != .current { self?.previousApp = app }
            }
        }
        // Resigning key covers Settings, About and the help alerts as well.
        for name in [NSWindow.didResignKeyNotification, NSPopover.didCloseNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleDelay) { self?.returnFocusIfIdle() }
            }
        }
    }

    /// Widgets and the reminder banner can't become key, so they don't count as open.
    static func shouldReturnFocus(isFrontmost: Bool, windows: [NSWindow]) -> Bool {
        isFrontmost && !hasOpenWindow(windows)
    }

    static func hasOpenWindow(_ windows: [NSWindow]) -> Bool {
        windows.contains { $0.isVisible && $0.canBecomeKey }
    }

    private func returnFocusIfIdle() {
        // Not `NSApp.isActive`: it lags behind when the user switches apps.
        let isFrontmost = NSWorkspace.shared.frontmostApplication == .current
        guard let previousApp, Self.shouldReturnFocus(isFrontmost: isFrontmost, windows: NSApp.windows) else { return }
        NSApp.yieldActivation(to: previousApp)
        previousApp.activate()
    }
}
