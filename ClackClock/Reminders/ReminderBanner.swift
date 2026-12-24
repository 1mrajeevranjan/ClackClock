import AppKit
import Combine
import SwiftUI

/// ClackClock's own alert for a ringing reminder, styled after a macOS
/// notification banner and on screen the instant the alarm starts. The
/// native notification can't promise that: usernoted held every banner on
/// this Mac back ~10s in its Apple Intelligence step (see CLAUDE.md), so the
/// native alert is withdrawn just before it's due
/// (`ReminderNotifications.handoverLead`). The panel never activates the app,
/// so it doesn't take focus from whatever is in front.
@MainActor
final class ReminderBannerController {
    private static let margin: CGFloat = 12

    private let panel: NSPanel
    private let hosting = NSHostingView(rootView: ReminderBannerStack(reminders: [], onDismiss: { _ in }, onSilence: {}))
    private let notifications: ReminderNotifications
    private let store: ReminderStore
    private let timerModel: CountdownTimer
    private var cancellables = Set<AnyCancellable>()

    init(notifications: ReminderNotifications, store: ReminderStore, timerModel: CountdownTimer) {
        self.notifications = notifications
        self.store = store
        self.timerModel = timerModel
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        // Above app windows like a real banner, below menus.
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = hosting

        // A finished countdown only chimed once: with the popover closed, nothing on
        // screen said so. While the timer itself is on screen, it already does.
        let timerFinishedUnseen = timerModel.$isFinished.removeDuplicates()
            .map { [weak timerModel] finished in finished && timerModel?.isDisplayActive == false }
        notifications.$ringingIDs.removeDuplicates()
            .combineLatest(timerFinishedUnseen)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] ids, timerFinished in self?.show(ids, timerFinished: timerFinished) }
            .store(in: &cancellables)
    }

    private static func timerLength(_ seconds: Int) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated))
    }

    private func show(_ ids: Set<UUID>, timerFinished: Bool) {
        let reminders = store.reminders.filter { ids.contains($0.id) }.sorted { $0.date < $1.date }
        guard !reminders.isEmpty || timerFinished, let screen = NSScreen.screens.first else {
            panel.orderOut(nil)
            return
        }
        hosting.rootView = ReminderBannerStack(
            reminders: reminders,
            finishedTimer: timerFinished ? Self.timerLength(timerModel.inputDuration) : nil,
            onDismiss: { [weak self] reminder in
                self?.notifications.handleResponse(actionIdentifier: ReminderNotifications.dismissActionIdentifier,
                                                   requestIdentifier: ReminderNotifications.identifier(for: reminder.id))
            },
            onSilence: { [weak self] in self?.notifications.stopAlarm() },
            onTimerDone: { [weak self] in self?.timerModel.reset() }
        )
        let size = hosting.fittingSize
        let area = screen.visibleFrame
        let frame = NSRect(x: area.maxX - size.width - Self.margin, y: area.maxY - size.height - Self.margin,
                           width: size.width, height: size.height)
        guard !panel.isVisible else {
            panel.setFrame(frame, display: true)
            return
        }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.setFrame(reduceMotion ? frame : frame.offsetBy(dx: 24, dy: 0), display: false)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(frame, display: true)
            panel.animator().alphaValue = 1
        }
        NSAccessibility.post(element: panel, notification: .announcementRequested, userInfo: [
            .announcement: (reminders.map { "Reminder: \($0.title)" } + (timerFinished ? ["Time’s up"] : [])).joined(separator: ", "),
            .priority: NSAccessibilityPriorityLevel.high.rawValue
        ])
    }
}

struct ReminderBannerStack: View {
    let reminders: [Reminder]
    /// How long the countdown that just ended was ("5 min"); nil without one.
    var finishedTimer: String?
    let onDismiss: (Reminder) -> Void
    let onSilence: () -> Void
    var onTimerDone: () -> Void = {}

    var body: some View {
        VStack(spacing: 8) {
            ForEach(reminders) { reminder in
                BannerCard(title: reminder.title, kind: "reminder",
                           detail: "Reminder · \(reminder.date.formatted(date: .omitted, time: .shortened))",
                           hint: "Silences the alarm", onDismiss: { onDismiss(reminder) }, onClick: onSilence)
            }
            if let finishedTimer {
                BannerCard(title: "Time’s up", kind: "timer", detail: "Timer · \(finishedTimer)",
                           hint: "Dismisses the timer", onDismiss: onTimerDone, onClick: onTimerDone)
            }
        }
        .fixedSize()
    }
}

/// App icon, bold title and a secondary line, with Dismiss as a capsule
/// button on the right — no hairline column, which looked like a seam in the
/// glass. Clicking the body only silences the alarm, as it does on the native
/// alert.
private struct BannerCard: View {
    private static let cornerRadius: CGFloat = 16

    let title: String
    let kind: String
    let detail: String
    let hint: String
    let onDismiss: () -> Void
    let onClick: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onClick) {
                HStack(spacing: 10) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 32, height: 32)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(3)
                        Text(detail)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title), \(kind)")
            .accessibilityHint(hint)

            Button("Dismiss", action: onDismiss)
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .padding(.trailing, 14)
                .accessibilityLabel("Dismiss \(title)")
        }
        .frame(width: 360)
        .fixedSize(horizontal: false, vertical: true)
        .background(VisualEffectBlur(cornerRadius: Self.cornerRadius, material: .popover))
        .overlay(
            RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
        )
    }
}
