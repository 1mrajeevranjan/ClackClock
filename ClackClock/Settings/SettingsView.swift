import SwiftUI

private enum SettingsTab: String, CaseIterable, Identifiable {
    case general, appearance, desktopClock, worldClocks

    var id: String { rawValue }

    var label: String {
        switch self {
        case .general: return "General"
        case .appearance: return "Appearance"
        case .desktopClock: return "Desktop Clock"
        case .worldClocks: return "World Clocks"
        }
    }

    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .appearance: return "paintbrush"
        case .desktopClock: return "macwindow"
        case .worldClocks: return "globe"
        }
    }
}

struct SettingsView: View {
    static let minimumWidth: CGFloat = 700
    let onContentHeightChange: (CGFloat) -> Void
    @EnvironmentObject var settings: AppSettings
    @ObservedObject var reminderNotifications: ReminderNotifications
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedTab: SettingsTab = .general
    @State private var pickingTimezoneFor: WorldClock.ID?
    @State private var addingClock = false
    /// The font hovered or arrowed to in the font grid, previewed before it's chosen.
    @State private var highlightedFont: WidgetFont?
    private var previewFont: WidgetFont { highlightedFont ?? settings.widgetFont }

    init(reminderNotifications: ReminderNotifications, onContentHeightChange: @escaping (CGFloat) -> Void = { _ in }) {
        self.reminderNotifications = reminderNotifications
        self.onContentHeightChange = onContentHeightChange
    }

    // ponytail: a still preview shares the clock renderer without another ticking timer.
    private static let previewTick = ClockTick(
        date: Date(), hour12: 10, hour24: 10, minute: 9, second: 30, isPM: false
    )

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 2) {
                ForEach(Array(SettingsTab.allCases.enumerated()), id: \.element) { index, tab in
                    SettingsSidebarRow(tab: tab, isSelected: selectedTab == tab) {
                        selectedTab = tab
                        highlightedFont = nil
                    }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                    .help("\(tab.label) (⌘\(index + 1))")
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Settings sections")
            .frame(width: 180)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    selectedTabContent
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(key: SettingsContentHeightKey.self, value: proxy.size.height)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: Self.minimumWidth, minHeight: 220)
        .background(Color(nsColor: .windowBackgroundColor))
        .onPreferenceChange(SettingsContentHeightKey.self, perform: onContentHeightChange)
        .preferredColorScheme(settings.theme.colorScheme)
        .onAppear { reminderNotifications.refresh() }
        .sheet(isPresented: Binding(
            get: { pickingTimezoneFor != nil || addingClock },
            set: { if !$0 { pickingTimezoneFor = nil; addingClock = false } }
        )) {
            if addingClock {
                TimezonePickerView(selection: Binding(
                    get: { TimeZone.current.identifier },
                    set: { settings.addWorldClock(timezoneID: $0) }
                ))
                .frame(width: 480, height: 540)
            } else if let id = pickingTimezoneFor, let binding = worldClockBinding(id) {
                TimezonePickerView(selection: binding.timezoneID)
                    .frame(width: 480, height: 540)
            }
        }
    }

    @ViewBuilder
    private var selectedTabContent: some View {
        switch selectedTab {
        case .general:
            settingsCard {
                SettingsRow("Launch at login", detail: settings.launchAtLoginIssue ?? "Ready whenever you start your Mac.") {
                    Toggle("Launch at login", isOn: $settings.launchAtLogin).fixedSize()
                }
            }
            settingsCard("Reminders") {
                SettingsRow("Notifications", detail: reminderNotifications.statusMessage) {
                    if reminderNotifications.authorizationStatus == .notDetermined {
                        Button("Enable Notifications") { reminderNotifications.enable() }
                            .disabled(reminderNotifications.isRequestingPermission)
                    } else if reminderNotifications.needsSystemSettings {
                        Button("Open Settings…") { reminderNotifications.openSystemSettings() }
                    } else {
                        Text("Allowed")
                            .foregroundStyle(.secondary)
                    }
                }
                Divider()
                SettingsRow("Notification sound") {
                    HStack(spacing: 8) {
                        SoundPopUpPicker(selection: $settings.reminderSound) { reminderNotifications.playPreview($0) }
                            .fixedSize()
                        Button { reminderNotifications.playPreview(settings.reminderSound) } label: {
                            Image(systemName: "speaker.wave.2.fill").frame(width: 24, height: 24)
                        }
                        .buttonStyle(.borderless)
                        .help("Preview notification sound")
                        .accessibilityLabel("Preview notification sound")
                    }
                }
                if let error = reminderNotifications.errorMessage {
                    Text(error).font(.caption).foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Label("Click the menu bar clock for your calendar, timer and stopwatch.", systemImage: "cursorarrow.click")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

        case .appearance:
            clockPreview
            settingsCard {
                SettingsRow("Appearance") {
                    Picker("Appearance", selection: $settings.theme) {
                        ForEach(AppTheme.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Divider()
                SettingsRow("Menu bar", detail: "Date shows only the day of the month.") {
                    Picker("Menu bar", selection: $settings.menuBarDisplay) {
                        ForEach(MenuBarDisplay.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Divider()
                // Here, not under Desktop Clock: it changes the menu bar and popover too.
                SettingsRow("Time format") {
                    Picker("Time format", selection: $settings.timeFormat) {
                        ForEach(TimeFormat.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Divider()
                SettingsRow("AM/PM style", detail: showsMeridiem ? nil : "Used with the 12-hour format.") {
                    Picker("AM/PM style", selection: $settings.meridiemStyle) {
                        ForEach(MeridiemStyle.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .disabled(!showsMeridiem)
                }
            }
            settingsCard("Digit font") {
                FontGridPicker(selection: $settings.widgetFont, highlighted: $highlightedFont)
            }

        case .desktopClock:
            clockPreview
            settingsCard {
                SettingsRow("Show widget", detail: "Keep the time visible on your wallpaper.") {
                    Toggle("Show widget", isOn: $settings.showDesktopOverlay).fixedSize()
                }
            }
            settingsCard("Layout") {
                SettingsRow("Size", detail: settings.fillScreen ? "Fill screen sizes the clock to your screen." : nil) {
                    Picker("Size", selection: $settings.overlaySize) {
                        ForEach(OverlaySize.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .disabled(settings.fillScreen)
                }
                Divider()
                SettingsRow("Fill screen") {
                    Toggle("Fill screen", isOn: $settings.fillScreen).fixedSize()
                }
                Divider()
                SettingsRow("Float across screen", detail: settings.fillScreen ? "Turn off Fill screen to let the clock float." : nil) {
                    Toggle("Float across screen", isOn: $settings.floatAcrossScreen).fixedSize()
                        .disabled(settings.fillScreen)
                }
                Divider()
                SettingsRow("Show date") {
                    Toggle("Show date", isOn: $settings.showDateOnOverlay).fixedSize()
                }
            }
            settingsCard("Style") {
                SettingsRow("Colour style") {
                    Picker("Colour style", selection: $settings.widgetColorStyle) {
                        ForEach(WidgetColorStyle.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Divider()
                SettingsRow("Card colour", detail: settings.widgetColorStyle == .monochrome ? "Monochrome keeps cards clear, like macOS widgets." : nil) {
                    CardTintPicker(selection: $settings.cardTint)
                        .disabled(settings.widgetColorStyle == .monochrome)
                }
                Divider()
                SettingsRow("Frosted glass", detail: "Cards turn translucent and blur what's behind them.") {
                    Toggle("Frosted glass", isOn: $settings.frostedCards).fixedSize()
                }
                if settings.systemWidgetDimming != .never {
                    Text(settings.systemWidgetDimming == .always
                         ? "Always dimmed to match macOS. Change this in System Settings › Desktop & Dock › Dim widgets on desktop."
                         : "Dims when an app is in front, just like macOS widgets.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

        case .worldClocks:
            if settings.worldClocks.isEmpty {
                ContentUnavailableView {
                    Label("No World Clocks", systemImage: "globe")
                } description: {
                    Text("Add a city to see its time below yours, in your menu bar or on your desktop.")
                } actions: {
                    addClockButton
                }
            }
            ForEach(settings.worldClocks) { clock in
                if let binding = worldClockBinding(clock.id) {
                    WorldClockCard(clock: binding) {
                        pickingTimezoneFor = clock.id
                    } onRemove: {
                        settings.removeWorldClock(id: clock.id)
                    }
                }
            }
            if !settings.worldClocks.isEmpty {
                HStack {
                    Text("\(settings.worldClocks.count) of \(WorldClock.maxCount) clocks")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    addClockButton
                }
            }
        }
    }

    private var addClockButton: some View {
        Button { addingClock = true } label: { Label("Add Clock", systemImage: "plus") }
            .buttonStyle(.borderedProminent)
            .disabled(!settings.canAddWorldClock)
    }

    /// World clocks pick their own format, so AM/PM can matter even when the main clock is 24-hour.
    private var showsMeridiem: Bool {
        settings.timeFormat == .twelveHour || settings.worldClocks.contains { $0.timeFormat == .twelveHour }
    }

    private var clockPreview: some View {
        VStack(spacing: 8) {
            SplitFlapClockFace(
                tick: Self.previewTick, scale: 0.6, showPedestal: false,
                meridiemStyle: settings.meridiemStyle, timeFormat: settings.timeFormat,
                glassCard: true, showOwnGlassPanel: false,
                fontName: previewFont.postscriptName
            )
            if selectedTab == .desktopClock && settings.showDateOnOverlay {
                DateFlapRow(date: Self.previewTick.date, scale: 0.6,
                            isDark: colorScheme == .dark, glassCard: true,
                            fontName: previewFont.postscriptName)
            }
        }
        .environment(\.glassTone, selectedTab == .desktopClock && settings.widgetColorStyle == .monochrome ? .monochrome : .vivid)
        .environment(\.cardTint, selectedTab == .desktopClock ? settings.cardTint : .standard)
        .environment(\.cardFrost, selectedTab == .desktopClock && settings.frostedCards ? .onPanel : .off)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        // Stands in for a wallpaper: white cards vanished on the near-white
        // window, and clear or frosted ones need something behind them.
        .background(LinearGradient(colors: [.blue.opacity(0.35), .indigo.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Clock preview, 10:09:30, \(previewFont.label) font")
    }

    private func settingsCard<Content: View>(_ title: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            }
            content()
        }
        .modifier(SettingsCardSurface())
    }

    private func worldClockBinding(_ id: WorldClock.ID) -> Binding<WorldClock>? {
        guard settings.worldClocks.contains(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { settings.worldClocks.first { $0.id == id } ?? WorldClock(timezoneID: "UTC") },
            set: { newValue in
                guard let index = settings.worldClocks.firstIndex(where: { $0.id == id }) else { return }
                settings.worldClocks[index] = newValue
            }
        )
    }
}

struct SettingsCardSurface: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(0.06)))
    }
}

/// A plain sidebar row: only the selected one is filled, so the list reads as
/// navigation instead of a stack of buttons.
private struct SettingsSidebarRow: View {
    let tab: SettingsTab
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: tab.icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 20)
                    .accessibilityHidden(true)
                Text(tab.label)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(Color.primary.opacity(isSelected ? 0.1 : (isHovered ? 0.05 : 0)),
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

private struct SettingsContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct SettingsRow<Content: View>: View {
    let title: String
    let detail: String?
    let content: Content

    init(_ title: String, detail: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.detail = detail
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ControlColumn(width: 220) { content.labelsHidden().toggleStyle(SmallSwitchStyle()) }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Switches at the size System Settings uses; pickers keep the regular one.
private struct SmallSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration).toggleStyle(.switch).controlSize(.small)
    }
}

/// Offers controls the column's standard width, but reports the width a rigid
/// control actually takes. A four-segment picker can't shrink to 220pt, and a
/// plain `.frame(width:)` let it spill left over the row's label and detail text.
/// A switch takes far less, leaving that text room to stay on one line.
private struct ControlColumn: Layout {
    let width: CGFloat

    private func fittedSize(_ subviews: Subviews, height: CGFloat?) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        let size = subview.sizeThatFits(ProposedViewSize(width: width, height: height))
        return CGSize(width: size.width, height: size.height)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        fittedSize(subviews, height: proposal.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let subview = subviews.first else { return }
        let size = fittedSize(subviews, height: proposal.height)
        subview.place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: ProposedViewSize(size))
    }
}

/// Swatches like System Settings' accent colour row. A menu picker can't
/// show the colours: macOS draws menu-item images as monochrome templates.
private struct CardTintPicker: View {
    @Binding var selection: CardTint
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        HStack(spacing: 4) {
            ForEach(CardTint.allCases) { tint in
                Button { selection = tint } label: {
                    Circle()
                        .fill(FlapColors.glassCardFill(isDark: colorScheme == .dark, tone: .vivid, tint: tint))
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.2), lineWidth: 0.5))
                        .frame(width: 16, height: 16)
                        .padding(2)
                        .overlay(Circle().strokeBorder(Color.primary.opacity(selection == tint ? 0.6 : 0), lineWidth: 1.5))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(tint.label)
                .accessibilityLabel("\(tint.label) cards")
                .accessibilityAddTraits(selection == tint ? .isSelected : [])
            }
        }
        .opacity(isEnabled ? 1 : 0.4)
    }
}

private struct TimezonePickerView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: String
    @State private var filterText = ""
    @State private var pendingSelection: String
    @State private var choices: [TimeZoneChoice]
    @FocusState private var searchFocused: Bool

    init(selection: Binding<String>) {
        _selection = selection
        _pendingSelection = State(initialValue: selection.wrappedValue)
        _choices = State(initialValue: TimeZoneChoice.all(including: selection.wrappedValue))
    }

    private var filteredChoices: [TimeZoneChoice] {
        choices.filter { $0.matches(filterText) }
    }

    var body: some View {
        let matches = filteredChoices
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Choose a time zone")
                    .font(.title2.weight(.semibold))
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search city or region", text: $filterText)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                        .accessibilityLabel("Search city or region")
                    if !filterText.isEmpty {
                        Button { filterText = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                    }
                }
                .padding(10)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .padding(20)

            Divider()
            ScrollViewReader { proxy in
                List(selection: $pendingSelection) {
                    ForEach(matches) { choice in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(choice.city).fontWeight(.medium)
                                Text(choice.id.replacingOccurrences(of: "_", with: " "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(choice.offsetLabel)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 5)
                        .tag(choice.id)
                        .id(choice.id)
                    }
                }
                .task {
                    // The first pass scrolls by estimated row heights and stops short of
                    // the current zone; once those rows exist, the second lands on it.
                    proxy.scrollTo(pendingSelection, anchor: .center)
                    try? await Task.sleep(for: .milliseconds(50))
                    proxy.scrollTo(pendingSelection, anchor: .center)
                }
                .onChange(of: filterText) {
                    // Return chooses what's on screen, not a zone the search has hidden.
                    let matches = filteredChoices
                    if let first = matches.first, !matches.contains(where: { $0.id == pendingSelection }) {
                        pendingSelection = first.id
                    }
                }
                .contextMenu(forSelectionType: String.self, menu: { _ in }) { ids in
                    // Double-click, as in any Mac chooser.
                    guard let id = ids.first else { return }
                    selection = id
                    dismiss()
                }
                .overlay {
                    if matches.isEmpty {
                        ContentUnavailableView.search(text: filterText)
                    }
                }
            }
            Divider()
            HStack {
                Text("Sorted by UTC offset")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Choose") {
                    selection = pendingSelection
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(matches.isEmpty)
            }
            .padding(20)
        }
        .onAppear { searchFocused = true }
    }
}
