import AppKit
import DwindleCore
import os

private let logger = Logger(subsystem: "com.ayaanshaikh.dwindle", category: "guard")
private let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

private enum DefaultsKey {
    static let clearAfterSeconds = "ClearAfterSeconds"
    static let pasteGuardEnabled = "PasteGuardEnabled"
    static let allowlist = "Allowlist"
    /// Wall-clock end of a pause; `distantFuture` for "until I resume".
    static let pausedUntil = "PausedUntil"
    static let welcomeShown = "WelcomeShown"
}

/// Monotonic milliseconds that keep counting while the Mac sleeps, so a timer
/// that ran out during sleep clears right after wake.
func nowMs() -> UInt64 {
    clock_gettime_nsec_np(CLOCK_MONOTONIC) / 1_000_000
}

/// A Cmd+V that is being held, either while its copy is still being scanned
/// or while the warning panel is up.
private struct HeldPaste {
    let keyDown: CGEvent
    let app: NSRunningApplication
}

@MainActor
final class AppController: NSObject, NSApplicationDelegate, PasteGuardDelegate, SettingsActions {
    private let pasteboard = NSPasteboard.general
    private let defaults = UserDefaults.standard
    private let clipboardGuard: ClipboardGuard
    private let pasteGuard = PasteGuard()
    /// Reads run off the main thread: on newer macOS a read can block on a
    /// privacy alert for seconds (docs/m0-findings.md).
    private let readQueue = DispatchQueue(label: "com.ayaanshaikh.dwindle.read", qos: .userInitiated)
    private let ownBundleID = Bundle.main.bundleIdentifier

    private var lastChangeCount: Int
    private var pollTimer: Timer?
    private var pollTicks = 0
    private var statusItem: NSStatusItem?
    private var rendered: (state: GuardState, seconds: UInt64, label: String?, paused: Bool)?
    private var held: HeldPaste?
    private var panel: WarningPanel?

    private let statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private lazy var clearNowItem = NSMenuItem(
        title: "Clear Now", action: #selector(clearNow), keyEquivalent: "")
    private lazy var pasteGuardItem = NSMenuItem(
        title: "Paste Guard", action: #selector(togglePasteGuard), keyEquivalent: "")
    private let pasteGuardStatusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private lazy var grantItem = NSMenuItem(
        title: "Open Accessibility Settings…", action: #selector(openAccessibilitySettings),
        keyEquivalent: "")
    private let pauseItem = NSMenuItem(title: "Pause", action: nil, keyEquivalent: "")
    private lazy var resumeItem = NSMenuItem(
        title: "Resume", action: #selector(resume), keyEquivalent: "")
    private lazy var launchAtLoginItem = NSMenuItem(
        title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")

    private let settings = SettingsModel()
    private lazy var settingsWindow = SettingsWindowController(model: settings)
    /// Wall-clock end of the current pause, for the menu. The core keeps the real deadline.
    private var pausedUntil: Date?

    override init() {
        // `defaults write com.ayaanshaikh.dwindle ClearAfterSeconds -float 5` overrides the
        // PRD default of 30 s until the settings window exists.
        let seconds = UserDefaults.standard.double(forKey: DefaultsKey.clearAfterSeconds)
        let clearAfterMs = seconds > 0 ? UInt64(seconds * 1000) : defaultClearAfterMs()
        // Bundle ids only; nil until the user changes the list, meaning the defaults.
        let storedAllowlist = UserDefaults.standard.stringArray(forKey: DefaultsKey.allowlist)
        clipboardGuard = ClipboardGuard(clearAfterMs: clearAfterMs, allowlist: storedAllowlist)
        lastChangeCount = NSPasteboard.general.changeCount
        super.init()
        pasteGuard.delegate = self
        settings.actions = self
        restorePause()
        logger.info("started, clear after \(clearAfterMs, privacy: .public) ms")
    }

    func start() {
        buildMenu()
        render(clipboardGuard.status(nowMs: nowMs()))

        // Permission is never requested here, only when the user turns the guard on.
        if pasteGuardEnabled, PasteGuard.isTrusted {
            startPasteGuard()
        }
        updatePasteGuardMenu()

        // NSPasteboard has no change notification, so poll about every 250 ms.
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)  // keep polling while a menu is open
        pollTimer = timer

        showWelcomeOnce()
    }

    /// With no Dock icon or window, a first launch looks like nothing happened.
    /// Open Settings once, with a note on where to find Dwindle.
    private func showWelcomeOnce() {
        guard !defaults.bool(forKey: DefaultsKey.welcomeShown) else { return }
        settings.showWelcome = true
        DispatchQueue.main.async {  // after the app has finished launching
            self.showSettings()
            self.defaults.set(true, forKey: DefaultsKey.welcomeShown)
        }
    }

    private func buildMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.autoenablesItems = false
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(.separator())
        clearNowItem.target = self
        menu.addItem(clearNowItem)
        menu.addItem(.separator())
        pasteGuardItem.target = self
        menu.addItem(pasteGuardItem)
        pasteGuardStatusLine.isEnabled = false
        menu.addItem(pasteGuardStatusLine)
        grantItem.target = self
        menu.addItem(grantItem)
        menu.addItem(.separator())

        let pauseMenu = NSMenu(title: "Pause")
        for (title, minutes) in [("For 15 Minutes", 15), ("For 1 Hour", 60), ("Until I Resume", 0)] {
            let item = NSMenuItem(title: title, action: #selector(pauseFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.tag = minutes
            pauseMenu.addItem(item)
        }
        pauseItem.submenu = pauseMenu
        menu.addItem(pauseItem)
        resumeItem.target = self
        menu.addItem(resumeItem)
        launchAtLoginItem.target = self
        menu.addItem(launchAtLoginItem)
        let settingsItem = NSMenuItem(
            title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "Quit Dwindle", action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q")
        item.menu = menu
        statusItem = item
        updatePauseMenu()
        updateLaunchAtLogin()
    }

    // MARK: Polling

    private func poll() {
        let count = pasteboard.changeCount
        if count != lastChangeCount {
            lastChangeCount = count
            handleCopy(changeCount: count)
        }
        let now = nowMs()
        // While a paste is held the user is deciding; don't pull the secret away mid-answer.
        if held == nil, let target = clipboardGuard.tick(currentChangeCount: Int64(count), nowMs: now) {
            clear(changeCount: target, reason: "timer")
        }
        let status = clipboardGuard.status(nowMs: nowMs())
        if pausedUntil != nil, !status.paused { endPause() }  // a timed pause ran out
        render(status)

        pollTicks += 1
        if pollTicks % 4 == 0 { checkPasteGuardPermission() }  // about once a second
    }

    private func handleCopy(changeCount count: Int) {
        let types = pasteboard.types ?? []
        let concealed = types.contains(concealedType)
        let source = sourceAppBundleID()

        // Concealed copies (password managers) and non-text copies are never read.
        guard !concealed, types.contains(.string) else {
            render(
                clipboardGuard.onCopy(
                    changeCount: Int64(count), text: nil, concealed: concealed, nowMs: nowMs()))
            if concealed {
                logger.info("skipped concealed copy from \(source, privacy: .public)")
            }
            return
        }

        let clipboardGuard = self.clipboardGuard
        readQueue.async { [weak self] in
            let pasteboard = NSPasteboard.general
            let text = pasteboard.string(forType: .string)
            // A newer copy arrived while reading; its own report will handle it.
            guard pasteboard.changeCount == count else { return }
            let status = clipboardGuard.onCopy(
                changeCount: Int64(count), text: text, concealed: false, nowMs: nowMs())
            if status.state == .armed {
                logger.notice(
                    "flagged \(status.patternName ?? "unknown", privacy: .public) from \(source, privacy: .public)"
                )
            }
            Task { @MainActor in self?.render(status) }
        }
    }

    /// The app in front when the copy was seen, never Dwindle itself.
    private func sourceAppBundleID() -> String {
        let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        return id == ownBundleID ? "unknown" : (id ?? "unknown")
    }

    // MARK: Clearing

    @objc private func clearNow() {
        guard
            let target = clipboardGuard.requestClear(
                currentChangeCount: Int64(pasteboard.changeCount))
        else { return }
        clear(changeCount: target, reason: "clear now")
    }

    /// Clears only if the pasteboard still holds the flagged copy. A newer copy
    /// must never be clobbered.
    private func clear(changeCount target: Int64, reason: StaticString) {
        guard pasteboard.changeCount == Int(target) else { return }
        let newCount = pasteboard.clearContents()
        lastChangeCount = newCount
        let status = clipboardGuard.didClear(
            clearedChangeCount: target, newChangeCount: Int64(newCount), nowMs: nowMs())
        logger.notice(
            "cleared \(status.patternName ?? "unknown", privacy: .public) (\(String(describing: reason), privacy: .public))"
        )
        render(status)
    }

    // MARK: Paste guard

    private var pasteGuardEnabled: Bool {
        get { defaults.bool(forKey: DefaultsKey.pasteGuardEnabled) }
        set { defaults.set(newValue, forKey: DefaultsKey.pasteGuardEnabled) }
    }

    func pasteGuardShouldHold(_ keyDown: CGEvent) -> Bool {
        // One held paste at a time; repeats while it is pending are dropped.
        if held != nil { return true }
        guard let app = NSWorkspace.shared.frontmostApplication,
            app.bundleIdentifier != ownBundleID
        else { return false }

        let count = pasteboard.changeCount
        if count != lastChangeCount { poll() }  // a copy the poller hasn't seen yet

        if clipboardGuard.hasSeen(changeCount: Int64(count)) {
            let decision = clipboardGuard.onPaste(
                targetBundleId: app.bundleIdentifier, currentChangeCount: Int64(count),
                nowMs: nowMs())
            guard case .warn = decision, let copy = keyDown.copy() else { return false }
            held = HeldPaste(keyDown: copy, app: app)
            DispatchQueue.main.async { self.resolveHeldPaste() }
            return true
        }

        // The copy is still being scanned. Hold the paste, then decide once the
        // scan on the serial read queue has finished.
        guard let copy = keyDown.copy() else { return false }
        held = HeldPaste(keyDown: copy, app: app)
        readQueue.async { [weak self] in
            Task { @MainActor in self?.resolveHeldPaste() }
        }
        return true
    }

    /// Decides a held paste: let it through, or show the warning.
    private func resolveHeldPaste() {
        guard let held, panel == nil else { return }
        let count = Int64(pasteboard.changeCount)
        let decision = clipboardGuard.onPaste(
            targetBundleId: held.app.bundleIdentifier, currentChangeCount: count, nowMs: nowMs())
        switch decision {
        case .pass:
            self.held = nil
            PasteGuard.repost(held.keyDown)
        case .warn(let patternName, let patternLabel):
            logger.notice(
                "held paste of \(patternName, privacy: .public) into \(held.app.bundleIdentifier ?? "unknown", privacy: .public)"
            )
            showWarning(for: held, patternLabel: patternLabel)
        }
    }

    private func showWarning(for held: HeldPaste, patternLabel: String) {
        let appName = held.app.localizedName ?? held.app.bundleIdentifier ?? "this app"
        let panel = WarningPanel(
            patternLabel: patternLabel, appName: appName, appIcon: held.app.icon
        ) { [weak self] choice in
            self?.answer(choice, for: held)
        }
        self.panel = panel
        panel.present()
    }

    private func answer(_ choice: WarningPanel.Choice, for held: HeldPaste) {
        panel = nil
        self.held = nil
        let bundleID = held.app.bundleIdentifier ?? "unknown"
        held.app.activate()  // hand focus back to the app being pasted into

        switch choice {
        case .allowOnce:
            logger.notice("allowed once into \(bundleID, privacy: .public)")
            repostAfterFocusReturns(held.keyDown)
        case .alwaysAllow:
            if let id = held.app.bundleIdentifier {
                saveAllowlist(clipboardGuard.allowAlways(bundleId: id))
            }
            logger.notice("always allowed \(bundleID, privacy: .public)")
            repostAfterFocusReturns(held.keyDown)
        case .cancelAndClear:
            logger.notice("cancelled paste into \(bundleID, privacy: .public)")
            if let target = clipboardGuard.requestClear(
                currentChangeCount: Int64(pasteboard.changeCount))
            {
                clear(changeCount: target, reason: "cancel and clear")
            }
        }
    }

    private func repostAfterFocusReturns(_ keyDown: CGEvent) {
        let event = keyDown
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            PasteGuard.repost(event)
        }
    }

    @objc private func togglePasteGuard() {
        setPasteGuard(!pasteGuardEnabled)
    }

    func setPasteGuard(_ enabled: Bool) {
        if !enabled {
            guard pasteGuardEnabled else { return }
            pasteGuardEnabled = false
            pasteGuard.stop()
            logger.notice("paste guard off")
        } else if !pasteGuardEnabled {
            if PasteGuard.isTrusted {
                pasteGuardEnabled = true
                startPasteGuard()
            } else {
                askForAccessibility()
            }
        }
        updatePasteGuardMenu()
    }

    /// Permission onboarding: explain first, then hand over to macOS.
    private func askForAccessibility() {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Turn on Paste Guard?"
        alert.informativeText = """
            Paste Guard holds Cmd+V when a flagged secret is on the clipboard and the app \
            you're pasting into isn't on your allowed list, then asks what to do.

            To hold a keystroke, macOS requires the Accessibility permission. Dwindle only \
            looks for Cmd+V. It doesn't record what you type, and detection and auto-clear \
            keep working without this permission.
            """
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Not Now")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        pasteGuardEnabled = true
        PasteGuard.requestTrust()
        logger.notice("paste guard on, waiting for Accessibility")
    }

    @objc func openAccessibilitySettings() {
        PasteGuard.requestTrust()
        PasteGuard.openAccessibilitySettings()
    }

    private func startPasteGuard() {
        if pasteGuard.start() {
            logger.notice("paste guard running")
        } else {
            logger.error("paste guard could not create its event tap")
        }
    }

    /// Starts the tap once the permission arrives; stops it if it is revoked.
    private func checkPasteGuardPermission() {
        guard pasteGuardEnabled else { return }
        let trusted = PasteGuard.isTrusted
        if trusted, !pasteGuard.isRunning {
            startPasteGuard()
        } else if !trusted, pasteGuard.isRunning {
            pasteGuard.stop()
            logger.notice("Accessibility revoked, paste guard paused")
        }
        updatePasteGuardMenu()
    }

    private func updatePasteGuardMenu() {
        pasteGuardItem.state = pasteGuardEnabled ? .on : .off
        let waiting = pasteGuardEnabled && !pasteGuard.isRunning
        pasteGuardStatusLine.title =
            waiting ? "Needs Accessibility permission" : ""
        pasteGuardStatusLine.isHidden = !waiting
        grantItem.isHidden = !waiting
        if settings.pasteGuardOn != pasteGuardEnabled { settings.pasteGuardOn = pasteGuardEnabled }
        if settings.pasteGuardWaiting != waiting { settings.pasteGuardWaiting = waiting }
    }

    // MARK: Pause

    @objc private func pauseFromMenu(_ sender: NSMenuItem) {
        pause(minutes: sender.tag)
    }

    /// Pauses detection and the paste guard. `minutes == 0` means until resumed.
    /// A secret flagged before the pause still clears on time.
    private func pause(minutes: Int) {
        let until = minutes > 0 ? Date(timeIntervalSinceNow: TimeInterval(minutes * 60)) : .distantFuture
        applyPause(until: until)
        defaults.set(until, forKey: DefaultsKey.pausedUntil)
        logger.notice("paused (\(minutes == 0 ? "until resumed" : "\(minutes) min", privacy: .public))")
    }

    @objc private func resume() {
        clipboardGuard.resume()
        endPause()
        logger.notice("resumed")
    }

    /// A pause survives a relaunch: an open-ended one stays, a timed one keeps its end time.
    private func restorePause() {
        guard let until = defaults.object(forKey: DefaultsKey.pausedUntil) as? Date else { return }
        if until > Date() {
            applyPause(until: until)
        } else {
            defaults.removeObject(forKey: DefaultsKey.pausedUntil)
        }
    }

    private func applyPause(until: Date) {
        if until == .distantFuture {
            clipboardGuard.pause(untilMs: nil)
        } else {
            let remainingMs = UInt64(max(0, until.timeIntervalSinceNow) * 1000)
            clipboardGuard.pause(untilMs: nowMs() + remainingMs)
        }
        pausedUntil = until
        updatePauseMenu()
        render(clipboardGuard.status(nowMs: nowMs()))
    }

    private func endPause() {
        pausedUntil = nil
        defaults.removeObject(forKey: DefaultsKey.pausedUntil)
        updatePauseMenu()
        render(clipboardGuard.status(nowMs: nowMs()))
    }

    private func updatePauseMenu() {
        let paused = pausedUntil != nil
        pauseItem.isHidden = paused
        resumeItem.isHidden = !paused
        if let until = pausedUntil, until != .distantFuture {
            resumeItem.title = "Resume (paused until \(until.formatted(date: .omitted, time: .shortened)))"
        } else {
            resumeItem.title = "Resume"
        }
    }

    // MARK: Launch at login

    @objc private func toggleLaunchAtLogin() {
        setLaunchAtLogin(!LaunchAtLogin.isEnabled)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LaunchAtLogin.set(enabled)
            settings.launchError = nil
            logger.notice("launch at login \(enabled ? "on" : "off", privacy: .public)")
        } catch {
            settings.launchError = "Couldn't change the login item: \(error.localizedDescription)"
            logger.error("launch at login change failed: \(error.localizedDescription, privacy: .public)")
        }
        updateLaunchAtLogin()
    }

    private func updateLaunchAtLogin() {
        let enabled = LaunchAtLogin.isEnabled
        let needsApproval = LaunchAtLogin.needsApproval
        launchAtLoginItem.state = enabled ? .on : (needsApproval ? .mixed : .off)
        settings.launchAtLogin = enabled || needsApproval
        settings.launchNeedsApproval = needsApproval
    }

    // MARK: Settings

    /// Opening Dwindle again while it runs (Finder, Spotlight, `open`) shows
    /// Settings, for anyone who can't find the menu bar icon.
    nonisolated func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        MainActor.assumeIsolated { showSettings() }
        return false
    }

    @objc private func showSettings() {
        settings.clearAfterSeconds = Double(clipboardGuard.clearAfterMs()) / 1000
        settings.setAllowedApps(clipboardGuard.allowlistIds())
        updatePasteGuardMenu()
        updateLaunchAtLogin()
        settingsWindow.show()
    }

    func setClearAfter(seconds: Double) {
        let ms = UInt64(seconds * 1000)
        clipboardGuard.setClearAfterMs(clearAfterMs: ms)
        if ms == defaultClearAfterMs() {
            defaults.removeObject(forKey: DefaultsKey.clearAfterSeconds)
        } else {
            defaults.set(seconds, forKey: DefaultsKey.clearAfterSeconds)
        }
        settings.clearAfterSeconds = seconds
        logger.notice("clear after \(ms, privacy: .public) ms")
    }

    func addAllowedApp(bundleID: String) {
        saveAllowlist(clipboardGuard.allowAlways(bundleId: bundleID))
        logger.notice("added \(bundleID, privacy: .public) to allowed apps")
    }

    func removeAllowedApps(_ bundleIDs: Set<String>) {
        var ids: [String] = []
        for id in bundleIDs {
            ids = clipboardGuard.removeFromAllowlist(bundleId: id)
            logger.notice("removed \(id, privacy: .public) from allowed apps")
        }
        saveAllowlist(ids)
    }

    func resetAllowedApps() {
        settings.setAllowedApps(clipboardGuard.resetAllowlist())
        defaults.removeObject(forKey: DefaultsKey.allowlist)
        logger.notice("allowed apps reset to defaults")
    }

    private func saveAllowlist(_ ids: [String]) {
        defaults.set(ids, forKey: DefaultsKey.allowlist)
        settings.setAllowedApps(ids)
    }

    // MARK: Menu bar

    private func render(_ status: GuardStatus) {
        let seconds = (status.remainingMs + 999) / 1000
        let key = (status.state, seconds, status.patternLabel, status.paused)
        if let rendered, rendered == key { return }
        rendered = key
        guard let button = statusItem?.button else { return }

        let label = status.patternLabel ?? "Secret"
        let symbol: String
        let accessibility: String
        switch status.state {
        case .idle where status.paused:
            symbol = "pause.circle"
            button.title = ""
            statusLine.title = "Paused"
            accessibility = "Dwindle: paused"
        case .idle:
            symbol = "doc.on.clipboard"
            button.title = ""
            statusLine.title = "Watching the clipboard"
            accessibility = "Dwindle: watching the clipboard"
        case .armed:
            symbol = "key.fill"
            button.title = " \(seconds)s"
            statusLine.title = "\(label) on clipboard, clears in \(seconds) s"
            accessibility = "Dwindle: \(label) on clipboard, clears in \(seconds) seconds"
        case .cleared:
            symbol = "checkmark.shield"
            button.title = ""
            statusLine.title = "Cleared \(label)"
            accessibility = "Dwindle: cleared \(label)"
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: accessibility)
        image?.isTemplate = true
        button.image = image
        button.imagePosition = .imageLeading
        button.setAccessibilityLabel(accessibility)
        clearNowItem.isEnabled = status.state == .armed
    }
}
