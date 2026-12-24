import SwiftUI

struct StopwatchView: View {
    private static let lapListHeight: CGFloat = 96

    @ObservedObject var stopwatch: Stopwatch
    @ObservedObject var settings: AppSettings
    @Environment(\.colorScheme) private var colorScheme

    private var hasElapsed: Bool { stopwatch.elapsedSeconds > 0 || stopwatch.centiseconds > 0 }

    var body: some View {
        VStack(spacing: 26) {
            FlipTimeDisplay(
                components: [stopwatch.elapsedSeconds / 3600, (stopwatch.elapsedSeconds / 60) % 60,
                             stopwatch.elapsedSeconds % 60, stopwatch.centiseconds],
                isDark: colorScheme == .dark,
                fontName: settings.widgetFont.postscriptName,
                // Hundredths use their actual unit, rather than the former misleading “ms”.
                unitLabels: ["hr", "min", "sec", "1/100"],
                lastComponentChangeIntervals: (0.1, Stopwatch.updateInterval)
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Elapsed time")
            .accessibilityValue("\(stopwatch.elapsedSeconds / 3600) hours, \((stopwatch.elapsedSeconds / 60) % 60) minutes, \(stopwatch.elapsedSeconds % 60) seconds")

            HStack(spacing: 12) {
                // Lap while running, Reset once paused, as in Clock: a running
                // stopwatch is no longer one stray click from being wiped.
                if stopwatch.isRunning {
                    Button { stopwatch.lap() } label: { Text("Lap").frame(minWidth: 40) }
                        .popoverActionButton()
                        .keyboardShortcut("l", modifiers: .command)
                        .help("Record a lap (⌘L)")
                } else {
                    Button { stopwatch.reset() } label: { Text("Reset").frame(minWidth: 40) }
                        .popoverActionButton()
                        .keyboardShortcut("r", modifiers: .command)
                        .help("Reset (⌘R)")
                        .disabled(!hasElapsed)
                }
                Button {
                    if stopwatch.isRunning { stopwatch.stop() } else { stopwatch.start() }
                } label: {
                    Label(stopwatch.isRunning ? "Pause" : (hasElapsed ? "Resume" : "Start"),
                          systemImage: stopwatch.isRunning ? "pause.fill" : "play.fill")
                        .frame(minWidth: 78)
                }
                .popoverActionButton(prominent: true)
                .keyboardShortcut(.space, modifiers: [])
                .help("Start or pause (Space)")
            }
            Group {
                if stopwatch.laps.isEmpty {
                    Text("Space to \(stopwatch.isRunning ? "pause · ⌘L for a lap" : "start · ⌘R to reset")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    lapList
                }
            }
            // One height either way, so the digits don't jump when the first lap lands.
            .frame(height: Self.lapListHeight, alignment: .top)
        }
        .controlSize(.large)
        .tint(.teal)
        .frame(maxWidth: .infinity, minHeight: 292)
        .padding(20)
        .modifier(PopoverCardSurface(tint: .teal))
    }

    /// Newest first, each with its own time and the total when it was taken.
    private var lapList: some View {
        VStack(spacing: 6) {
            ForEach(Array(stopwatch.laps.enumerated().reversed()), id: \.offset) { index, total in
                HStack {
                    Text("Lap \(index + 1)").foregroundStyle(.secondary)
                    Spacer()
                    Text(Self.text(total - (index > 0 ? stopwatch.laps[index - 1] : 0)))
                    Text(Self.text(total))
                        .foregroundStyle(.secondary)
                        .frame(width: 84, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.callout.monospacedDigit())
        .scrolls(above: Self.lapListHeight)
    }

    private static func text(_ time: TimeInterval) -> String {
        Duration.seconds(time).formatted(.time(pattern: .minuteSecond(padMinuteToLength: 2, fractionalSecondsLength: 2)))
    }
}
