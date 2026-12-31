import SwiftUI

struct WorldClockCard: View {
    @Binding var clock: WorldClock
    let onPickTimezone: () -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "globe")
                    .font(.title2.weight(.light))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(clock.displayName)
                        .font(.headline)
                        .lineLimit(1)
                    Text(WorldClock.offsetLabel(for: clock.timeZone))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(role: .destructive, action: onRemove) {
                    Image(systemName: "minus.circle")
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .help("Remove this clock")
                .accessibilityLabel("Remove \(clock.displayName) clock")
            }

            SettingsRow("Time zone") {
                Button(action: onPickTimezone) {
                    HStack {
                        Text(clock.timezoneID.replacingOccurrences(of: "_", with: " "))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.up.chevron.down").font(.caption2)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Choose time zone")
                .accessibilityLabel("Time zone, \(clock.timezoneID). Choose time zone")
            }

            SettingsRow("Name") {
                TextField("Clock name", text: $clock.customLabel, prompt: Text(WorldClock.cityName(for: clock.timezoneID)))
                    .textFieldStyle(.roundedBorder)
                    .help("Leave empty to use the city name")
            }
            Divider()
            SettingsRow("Show in pop-up", detail: "Below your local time when you click the menu bar clock.") {
                Toggle("Show in pop-up", isOn: $clock.showsInPopover).fixedSize()
            }
            SettingsRow("Show in menu bar") {
                Toggle("Show in menu bar", isOn: $clock.showsInMenuBar).fixedSize()
            }
            SettingsRow("Show as widget") {
                Toggle("Show as widget", isOn: $clock.showsAsWidget).fixedSize()
            }
            Divider()
            SettingsRow("Size") {
                Picker("Size", selection: $clock.widgetSize) {
                    ForEach(OverlaySize.allCases) { Text($0.label).tag($0) }
                }
                .disabled(!clock.showsAsWidget)
                .help(clock.showsAsWidget ? "Widget size" : "Show this clock as a widget to size it")
            }
            SettingsRow("Time format") {
                Picker("Time format", selection: $clock.timeFormat) {
                    ForEach(TimeFormat.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
            }
        }
        .modifier(SettingsCardSurface())
    }
}
