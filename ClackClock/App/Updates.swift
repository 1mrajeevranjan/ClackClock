import AppKit
#if !DEBUG
import Sparkle
#endif

/// The running version's release notes, shown once in the popover after an
/// update. They come from the website's update feed: `UpdateController` saves
/// them just before installing, so the app needs no network of its own and a
/// fresh install, which has nothing "new" to its user, shows none.
final class WhatsNew: ObservableObject {
    struct Line: Equatable {
        /// The bold lead-in ("Laps"), when the note has one.
        var title: String?
        var text: String
    }

    private static let versionKey = "whatsNewVersion"
    private static let notesKey = "whatsNewNotes"

    let version: String
    @Published private(set) var lines: [Line] = []
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard,
         version: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") {
        self.defaults = defaults
        self.version = version
        // A downloaded update that isn't installed yet has saved a newer version's notes.
        guard defaults.string(forKey: Self.versionKey) == version else { return }
        lines = Self.lines(inHTML: defaults.string(forKey: Self.notesKey) ?? "")
    }

    func save(html: String, for version: String) {
        defaults.set(version, forKey: Self.versionKey)
        defaults.set(html, forKey: Self.notesKey)
    }

    func dismiss() {
        defaults.removeObject(forKey: Self.versionKey)
        defaults.removeObject(forKey: Self.notesKey)
        lines = []
    }

    /// The website writes each note as `<li><b>Title</b> — text</li>`; notes
    /// without a list fall back to one line per paragraph.
    static func lines(inHTML html: String) -> [Line] {
        guard let document = try? XMLDocument(xmlString: "<html><body>\(html)</body></html>", options: [.documentTidyHTML, .nodeLoadExternalEntitiesNever]) else { return [] }
        let items = (try? document.nodes(forXPath: "//li")) ?? []
        let nodes = items.isEmpty ? (try? document.nodes(forXPath: "//p | //body[not(.//p)]")) ?? [] : items
        return nodes.compactMap { node in
            let text = tidied(node.stringValue)
            guard !text.isEmpty else { return nil }
            let title = tidied((try? node.nodes(forXPath: "./b | ./strong"))?.first?.stringValue)
            guard !title.isEmpty, text.hasPrefix(title) else { return Line(text: text) }
            let rest = text.dropFirst(title.count).drop { " —–-:".contains($0) }
            return rest.isEmpty ? Line(text: text) : Line(title: title, text: String(rest))
        }
    }

    private static func tidied(_ text: String?) -> String {
        (text ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// Installs new versions from mishorastudio.com without asking.
///
/// Sparkle checks the feed hourly (at launch when an hour has passed) and on
/// wake, downloads in the background, then hands over an install it would
/// normally run at quit. It
/// runs as soon as `isIdle` allows — a relaunch loses a running timer or
/// stopwatch and closes whatever is open — or at quit, whichever comes first.
/// Debug builds never update themselves.
@MainActor
final class UpdateController: NSObject {
    private let whatsNew: WhatsNew
    private let isIdle: () -> Bool

    init(whatsNew: WhatsNew, isIdle: @escaping () -> Bool) {
        self.whatsNew = whatsNew
        self.isIdle = isIdle
        super.init()
        #if !DEBUG
        start()
        #endif
    }

    #if !DEBUG
    private static let checkInterval: TimeInterval = 60 * 60
    private static let idleCheckInterval: TimeInterval = 30
    /// A Mac that just woke needs a moment to rejoin the network.
    private nonisolated static let wakeDelay: TimeInterval = 20

    private var controller: SPUStandardUpdaterController?
    private var idleTimer: Timer?

    private func start() {
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
        self.controller = controller
        // Also in code: a value stored in the user's defaults would win over Info.plist's.
        controller.updater.automaticallyChecksForUpdates = true
        controller.updater.automaticallyDownloadsUpdates = true
        controller.updater.updateCheckInterval = Self.checkInterval
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.wakeDelay) {
                guard !controller.updater.sessionInProgress else { return }
                controller.updater.checkForUpdatesInBackground()
            }
        }
    }

    private func installWhenIdle(_ install: @escaping () -> Void) {
        idleTimer?.invalidate()
        guard !isIdle() else { return install() }
        // ponytail: polls; the things that keep the app busy have no shared signal to wait on.
        idleTimer = Timer.scheduledTimer(withTimeInterval: Self.idleCheckInterval, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, self.isIdle() else { return }
                timer.invalidate()
                install()
            }
        }
    }
    #endif
}

#if !DEBUG
extension UpdateController: SPUUpdaterDelegate {
    /// The update is downloaded and ready. Returning `true` takes the install
    /// over; Sparkle still runs it if the app quits first.
    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        whatsNew.save(html: item.itemDescription ?? "", for: item.displayVersionString)
        installWhenIdle(immediateInstallHandler)
        return true
    }
}
#endif
