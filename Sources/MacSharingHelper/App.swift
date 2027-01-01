import AppKit
import HelperCore
import IOKit.pwr_mgt
import ServiceManagement
import UserNotifications

@main
enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        let helper = Helper()
        app.delegate = helper
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(helper) { app.run() }
    }
}

@MainActor
final class Helper: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var rules = Rules()
    private var watcher = LinkWatcher()
    private var log: DropLog?
    private var logProblem = false
    private var saveProblem = false
    private var updating = false
    private var nudger: Nudger!
    private var reader: LogReader!
    private var activity: NSObjectProtocol?
    private var awake: Awake!
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let file = URL.applicationSupportDirectory.appending(path: "Mac Sharing Helper/drops.csv")

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Without this, macOS slows the timers of an app that has no window.
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Keeping Universal Control connected")
        rules.paused = UserDefaults.standard.bool(forKey: "paused")
        rules.keepAwake = UserDefaults.standard.bool(forKey: "keepAwake")
        rules.lightScreen = UserDefaults.standard.bool(forKey: "lightScreen")
        rules.screenDark = CGDisplayIsAsleep(CGMainDisplayID()) != 0
        do { log = try DropLog(file: file) } catch { saveProblem = true }

        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu

        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
        center.addObserver(self, selector: #selector(screenSlept), name: NSWorkspace.screensDidSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(screenWoke), name: NSWorkspace.screensDidWakeNotification, object: nil)
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }

        awake = Awake { [weak self] in self?.refresh() }
        nudger = Nudger { [weak self] in self?.refresh() } onSignal: { [weak self] in self?.lightScreen() }
        reader = LogReader { [weak self] in self?.read($0, isNew: $1) } onProblem: { [weak self] in
            guard let self, logProblem != $0 else { return }
            logProblem = $0
            refresh()
        }
        refresh()
    }

    func applicationWillTerminate(_ notification: Notification) {
        nudger.listen(false)
        nudger.run(false)
        awake.hold(false)
        reader.stop()
    }

    private func read(_ line: LogLine, isNew: Bool) {
        if let drop = watcher.read(line), isNew {
            if log != nil {
                do {
                    try log?.add(drop)
                    saveProblem = false
                } catch { saveProblem = true }
            }
            if rules.shouldAlert(drop) { alert(drop) }
        }
        refresh()
    }

    private func alert(_ drop: Drop) {
        let content = UNMutableNotificationContent()
        content.title = "Universal Control dropped"
        content.body = drop.kind.rawValue
        // One fixed name, so a run of drops replaces the last alert instead of piling up.
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "drop", content: content, trigger: nil))
    }

    // MARK: What the owner sees

    private var status: (text: String, symbol: String) {
        if rules.paused { return ("Paused", "pause.circle") }
        if let problem = nudger.problem { return (problem, "exclamationmark.triangle") }
        if logProblem { return ("Nudging, but cannot see drops on this Mac", "exclamationmark.triangle") }
        switch watcher.link {
        case .connected: return ("Connected", "keyboard")
        case .dropped: return ("Dropped", "exclamationmark.triangle")
        case .notSeenYet: return ("Waiting for the other Mac", "keyboard.badge.ellipsis")
        }
    }

    private func refresh() {
        guard let nudger else { return }
        nudger.listen(rules.shouldListen)
        nudger.run(rules.shouldNudge)
        if rules.takeSignal(ready: nudger.ready) { nudger.signal() }
        awake.hold(rules.shouldStayAwake(pluggedIn: Awake.pluggedIn))
        let image = NSImage(systemSymbolName: status.symbol, accessibilityDescription: nil)
        image?.isTemplate = true
        item.button?.image = image
        item.button?.setAccessibilityLabel("Mac Sharing Helper: \(status.text)")
        item.button?.toolTip = status.text
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        add(menu, status.text)
        let today = log?.today() ?? []
        add(menu, saveProblem ? "Drops could not be saved" : "Drops today: \(today.count)")
        for drop in today.suffix(5).reversed() {
            add(menu, "\(drop.time.formatted(date: .omitted, time: .shortened))  \(drop.kind.rawValue)").indentationLevel = 1
        }
        menu.addItem(.separator())
        add(menu, rules.paused ? "Resume" : "Pause", #selector(togglePause))
        let stayAwake = add(menu, "Keep This Mac Awake", #selector(toggleAwake))
        stayAwake.state = rules.keepAwake ? .on : .off
        if rules.keepAwake, !Awake.pluggedIn { stayAwake.title = "Keep This Mac Awake (when plugged in)" }
        let light = add(menu, "Light This Screen With the Other Mac", #selector(toggleLight))
        light.state = rules.lightScreen ? .on : .off
        add(menu, "Show All Drops", #selector(showLog)).isEnabled = !(log?.drops.isEmpty ?? true)
        let login = add(menu, "Open at Login", #selector(toggleLogin))
        switch SMAppService.mainApp.status {
        case .enabled: login.state = .on
        case .requiresApproval:
            login.state = .mixed
            login.title = "Open at Login (allow it in System Settings)"
        default: login.state = .off
        }
        let update = add(menu, updating ? "Updating…" : "Check for Updates", #selector(checkForUpdates))
        update.isEnabled = !updating
        menu.addItem(.separator())
        add(menu, "Version \(Self.version)")
        add(menu, "Quit", #selector(quit), key: "q")
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector? = nil, key: String = "") -> NSMenuItem {
        let row = NSMenuItem(title: title, action: action, keyEquivalent: key)
        row.target = self
        row.isEnabled = action != nil
        menu.addItem(row)
        return row
    }

    // MARK: Actions

    @objc private func togglePause() {
        rules.paused.toggle()
        UserDefaults.standard.set(rules.paused, forKey: "paused")
        refresh()
    }

    @objc private func toggleAwake() {
        rules.keepAwake.toggle()
        UserDefaults.standard.set(rules.keepAwake, forKey: "keepAwake")
        refresh()
    }

    @objc private func toggleLight() {
        rules.lightScreen.toggle()
        UserDefaults.standard.set(rules.lightScreen, forKey: "lightScreen")
        refresh()
    }

    @objc private func showLog() { NSWorkspace.shared.open(file) }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        if service.status == .requiresApproval { return SMAppService.openSystemSettingsLoginItems() }
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    private static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    private static let releases = URL(string: "https://api.github.com/repos/holland-built/mac-sharing-helper/releases/latest")!

    @objc private func checkForUpdates() {
        guard !updating else { return }
        guard let signer = Updater.ownRequirement() else {
            return say("Could not update", "This copy is not signed, so it cannot check a new one. Install it again by hand.")
        }
        updating = true
        let app = Bundle.main.bundleURL
        let updater = Updater(feed: Self.releases, app: app, version: Self.version, requirement: signer)
        Task {
            defer { updating = false }
            do {
                guard try await updater.run() else { return say("You have the newest version", "Version \(Self.version)") }
                let fresh = NSWorkspace.OpenConfiguration()
                fresh.createsNewApplicationInstance = true
                do {
                    _ = try await NSWorkspace.shared.openApplication(at: app, configuration: fresh)
                    NSApp.terminate(nil)
                } catch { say("Updated", "Quit the helper and open it again to use the new version.") }
            } catch Updater.Problem.wrongSignature {
                say("The update was not installed", "It was not signed by the maker of this app, so it was thrown away.")
            } catch {
                say("Could not update", "You still have version \(Self.version). Check the internet connection and try again.")
            }
        }
    }

    private func say(_ title: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        NSApp.activate()
        alert.runModal()
    }

    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func screenSlept() {
        rules.screenDark = true
        refresh()
    }

    @objc private func screenWoke() {
        rules.screenWoke()
        refresh()
    }

    private func lightScreen() {
        guard rules.shouldLight(stillDark: CGDisplayIsAsleep(CGMainDisplayID()) != 0) else { return }
        var id: IOPMAssertionID = 0
        if IOPMAssertionDeclareUserActivity("Light This Screen" as CFString, kIOPMUserActiveLocal, &id) == kIOReturnSuccess {
            // Held for 5 seconds, as Apple's caffeinate does, so the screen has time to light. Its own timer then runs.
            Task {
                try? await Task.sleep(for: .seconds(5))
                IOPMAssertionRelease(id)
            }
            rules.litScreen()
            refresh()
        }
    }

    @objc private func willSleep() {
        rules.sleep()
        refresh()
    }

    @objc private func didWake() {
        rules.wake()
        refresh()
    }
}
