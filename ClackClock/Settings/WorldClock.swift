import Foundation

/// One extra time-zone clock beside the main (local) one. Each can appear in
/// the popover, in the menu bar, as a desktop widget, or any mix of them, with
/// its own widget size and 12/24-hour format; font, theme, colour style and the date row stay shared
/// with the main clock so every clock reads as one family.
struct WorldClock: Codable, Identifiable, Equatable {
    static let maxCount = 5

    var id = UUID()
    var timezoneID: String
    /// User-chosen name ("Mom", "HQ"). Empty means "use the city".
    var customLabel: String = ""
    var showsInPopover: Bool = true
    var showsInMenuBar: Bool = true
    var showsAsWidget: Bool = false
    var widgetSize: OverlaySize = .full
    var timeFormat: TimeFormat = .twelveHour

    var timeZone: TimeZone { TimeZone(identifier: timezoneID) ?? .current }

    /// What the clock is called everywhere it appears — the custom label if
    /// there is one, otherwise the city from the zone identifier
    /// ("America/New_York" -> "New York").
    var displayName: String {
        let trimmed = customLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.cityName(for: timezoneID) : trimmed
    }

    static func cityName(for identifier: String) -> String {
        let last = identifier.split(separator: "/").last.map(String.init) ?? identifier
        return last.replacingOccurrences(of: "_", with: " ")
    }

    /// "UTC+05:30" — for the current moment, so it follows daylight saving.
    static func offsetLabel(for timeZone: TimeZone, at date: Date = Date()) -> String {
        let seconds = timeZone.secondsFromGMT(for: date)
        let sign = seconds < 0 ? "-" : "+"
        let magnitude = abs(seconds)
        return String(format: "UTC%@%02d:%02d", sign, magnitude / 3600, (magnitude / 60) % 60)
    }

    /// The day over there, only when it isn't the same day here.
    static func weekday(in timeZone: TimeZone, at date: Date, local: TimeZone = .current) -> String? {
        func name(in zone: TimeZone) -> String {
            var style = Date.FormatStyle.dateTime.weekday(.wide)
            style.timeZone = zone
            return date.formatted(style)
        }
        let there = name(in: timeZone)
        return there == name(in: local) ? nil : there
    }

    /// The short tag shown beside the digits in the menu bar. Capped so one
    /// long custom name can't crowd other status items out of the bar.
    static let menuBarLabelLimit = 10

    var menuBarLabel: String {
        let name = displayName.uppercased()
        guard name.count > Self.menuBarLabelLimit else { return name }
        return String(name.prefix(Self.menuBarLabelLimit - 1)) + "…"
    }
}

extension WorldClock {
    /// Clocks saved before `showsInPopover` existed lack its key, and one
    /// failed read would drop the whole list. They join the popover too,
    /// unless they were switched off.
    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        id = try saved.decode(UUID.self, forKey: .id)
        timezoneID = try saved.decode(String.self, forKey: .timezoneID)
        customLabel = try saved.decode(String.self, forKey: .customLabel)
        showsInMenuBar = try saved.decode(Bool.self, forKey: .showsInMenuBar)
        showsAsWidget = try saved.decode(Bool.self, forKey: .showsAsWidget)
        showsInPopover = try saved.decodeIfPresent(Bool.self, forKey: .showsInPopover) ?? (showsInMenuBar || showsAsWidget)
        widgetSize = try saved.decode(OverlaySize.self, forKey: .widgetSize)
        timeFormat = try saved.decode(TimeFormat.self, forKey: .timeFormat)
    }
}

/// A snapshot per picker presentation keeps UTC sorting out of the typing path.
struct TimeZoneChoice: Identifiable {
    let id: String
    let city: String
    let offset: Int
    let offsetLabel: String
    /// "India Standard Time", so a country finds zones named only for a city.
    let zoneName: String

    init?(identifier: String, at date: Date) {
        guard let zone = TimeZone(identifier: identifier) else { return nil }
        id = identifier
        city = WorldClock.cityName(for: identifier)
        offset = zone.secondsFromGMT(for: date)
        offsetLabel = WorldClock.offsetLabel(for: zone, at: date)
        zoneName = zone.localizedName(for: .standard, locale: .current) ?? ""
    }

    func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "/", with: " ")
        return query.isEmpty || id.replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "/", with: " ").localizedStandardContains(query)
            || zoneName.localizedStandardContains(query)
    }

    static func all(including identifier: String, at date: Date = Date()) -> [Self] {
        // macOS accepts aliases such as Asia/Kolkata that its known-identifiers list omits.
        // Kolkata is always offered: the list has only its old name, Calcutta.
        let identifiers = Set(TimeZone.knownTimeZoneIdentifiers + ["Asia/Kolkata", identifier])
        return identifiers.compactMap { Self(identifier: $0, at: date) }
            .sorted { $0.offset == $1.offset ? $0.id < $1.id : $0.offset < $1.offset }
    }
}
