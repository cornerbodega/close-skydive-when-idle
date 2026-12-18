import AppKit
import AVFoundation

func instances() -> [NSRunningApplication] {
    NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier == target && !$0.isTerminated }
}

func snapshot(_ app: NSRunningApplication) -> ProcessSnapshot {
    let pid = app.processIdentifier
    let identity = app.launchDate.flatMap { date in
        app.isFinishedLaunching && !app.isTerminated && pid > 0
            ? Instance(pid: pid, launched: date) : nil
    }
    return ProcessSnapshot(bundleID: app.bundleIdentifier ?? "",
                           path: app.bundleURL?.standardizedFileURL.path, instance: identity)
}

let portable = CommandLine.arguments.contains("--try")
let directory = portable
    ? Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Trial")
    : FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/IdleReview")
let config = directory.appendingPathComponent("settings.json")
let setupFile = directory.appendingPathComponent("setup-id")
func settings() -> Settings? {
    guard let data = try? Data(contentsOf: config),
          let value = try? JSONDecoder().decode(Settings.self, from: data), value.valid else { return nil }
    return value
}

@MainActor
final class Monitor: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let header = MenuHeader()
    private let hold = NSMenuItem(), interval = NSMenuItem(), enable = NSMenuItem()
    private let checkItem = NSMenuItem(), checkResult = NSMenuItem(), restart = NSMenuItem()
    private var speechCheck: SpeechCheck?
    private let setupID: String = {
        guard !portable, let raw = try? String(contentsOf: setupFile, encoding: .utf8),
              let id = UUID(uuidString: raw) else { return "none" }
        return id.uuidString
    }()
    private var permissionAttempts = 0
    private var nextPermissionAttempt: Double = 0
    private var inputCheckStarted: Double?
    private var inputChecked = false
    private var setupEnded = false
    private var now: Double { AVAudioTime.seconds(forHostTime: mach_continuous_time()) }
    var policy = IdlePolicy()
    var current: Instance?
    private var verified = false
    var pending: NSRunningApplication?
    var microphone: Microphone?
    var lastEvent = "started"
    var lastStatus = ""
    var editing = false
    var menuOpen = false
    private var menuOpened = false
    private var offeredControls = false
    private var controls: NSWindow?
    private let controlStatus = NSTextField(wrappingLabelWithString: "Starting…")
    private let controlToggle = NSButton()
    private let controlInterval = NSButton()
    private var awaitingFirstSample = true
    var sent = false
    private var cutoff: Double?
    private var settingsError = false
    var retry = Date.distantPast

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(header.item)
        let settingsItem = menu.addItem(withTitle: "Idle Review Settings…", action: #selector(showControls), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(.separator())
        for (entry,title,action) in [(hold,"Start Monitoring",#selector(toggleHold)),
                                     (restart,"Restart Countdown",#selector(restartTimer)),
                                     (interval,"Set Silence Interval…",#selector(editInterval)),
                                     (checkItem,"Check Microphone (10s)",#selector(checkMicrophone)),
                                     (enable,"Enable Microphone…",#selector(authorize))] {
            entry.title = title
            entry.target = self
            entry.action = action
            menu.addItem(entry)
        }
        checkResult.isHidden = true
        menu.addItem(checkResult)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Auto-quit can interrupt Skydive work", action: nil, keyEquivalent: "")
        if portable {
            menu.addItem(withTitle: "Local build • No login job", action: nil, keyEquivalent: "")
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Idle Review", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        item.isVisible = true
        item.button?.title = "IR"
        item.button?.setAccessibilityLabel("Idle Review")
        RunLoop.main.add(Timer(timeInterval: 1, target: self, selector: #selector(update),
                               userInfo: nil, repeats: true), forMode: .common)
        update()
    }

    func menuWillOpen(_ menu: NSMenu) {
        menuOpen = true
        menuOpened = true
    }
    func menuDidClose(_ menu: NSMenu) { menuOpen = false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showControls()
        return true
    }

    @objc private func showControls() {
        guard !editing else { return }
        if controls == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 406, height: 204),
                                  styleMask: [.titled, .closable, .miniaturizable],
                                  backing: .buffered, defer: false)
            window.title = "Idle Review Settings"
            window.isReleasedWhenClosed = false
            let heading = NSTextField(labelWithString: "Close Skydive When Idle")
            heading.font = .systemFont(ofSize: 18, weight: .semibold)
            let note = NSTextField(wrappingLabelWithString: "The timer keeps running in this window. Stop monitoring to protect work in progress.")
            note.textColor = .secondaryLabelColor
            controlStatus.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
            for (button, action) in [(controlToggle, #selector(toggleHold)), (controlInterval, #selector(editInterval))] {
                button.bezelStyle = .rounded
                button.target = self
                button.action = action
            }
            let buttons = NSStackView(views: [controlToggle, controlInterval])
            buttons.orientation = .horizontal
            let stack = NSStackView(views: [heading, controlStatus, note, buttons])
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = 14
            stack.frame = NSRect(x: 22, y: 18, width: 362, height: 168)
            controlStatus.preferredMaxLayoutWidth = 362
            note.preferredMaxLayoutWidth = 362
            window.contentView?.addSubview(stack)
            window.center()
            controls = window
        }
        NSApp.activate()
        controls?.deminiaturize(nil)
        controls?.makeKeyAndOrderFront(nil)
    }

    private var menuState: String {
        guard item.isVisible, item.menu != nil, let button = item.button,
              !button.isHiddenOrHasHiddenAncestor, !button.visibleRect.isEmpty,
              let window = button.window, window.isVisible, let screen = window.screen else {
            return "unconfirmed"
        }
        let rect = window.convertToScreen(button.convert(button.bounds, to: nil))
        guard screen.frame.contains(rect), !rect.isEmpty else { return "unconfirmed" }
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
           rect.maxY > left.minY && rect.minX < right.minX && rect.maxX > left.maxX {
            return "unconfirmed"
        }
        return window.occlusionState.contains(.visible) ? "onscreen" : "unconfirmed"
    }

    @objc func authorize() {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined,
              now >= nextPermissionAttempt else { return }
        NSApp.activate()
        permissionAttempts += 1
        nextPermissionAttempt = now + 15
        AVCaptureDevice.requestAccess(for: .audio) { _ in }
    }

    private func requestPermission(_ auth: AVAuthorizationStatus) {
        if auth == .restricted {
            show("IR ?", "Microphone access restricted", readiness: "restricted")
        } else if auth == .notDetermined {
            // macOS exposes the decision, not whether its permission sheet is visible.
            if !portable && permissionAttempts < 2 { authorize() }
            show("IR ?", "Waiting for microphone permission", readiness: "permission\(permissionAttempts)")
        } else {
            show("IR ?", "Microphone access blocked", readiness: "denied")
        }
    }

    // Only a foreground installation needs a sample when Skydive is absent.
    // This branch always returns to the run loop before target selection.
    private func checkSetupInput() {
        if inputCheckStarted == nil {
            reset()
            inputCheckStarted = now
            let input = Microphone()
            do {
                try input.start()
                microphone = input
            } catch {
                show("IR ?", "Cannot start microphone", readiness: "audioFailed")
                return
            }
        }
        if let mic = microphone, mic.read() != .unavailable {
            reset()
            inputChecked = true
            show("IR …", "Local classifier responded • checking Skydive")
        } else if microphone == nil || now - (inputCheckStarted ?? now) >= 10 {
            reset()
            show("IR ?", "No usable microphone classification", readiness: "audioFailed")
        } else {
            show("IR Mic", "Checking local audio input", readiness: "checking")
        }
    }

    @objc private func restartTimer() {
        cutoff = nil
        policy = IdlePolicy(threshold: policy.threshold)
        show("IR …", "Countdown restarted")
    }

    private func endCheck(_ result: String) {
        reset()
        checkItem.title = "Check Microphone (10s)"
        checkResult.title = result
        checkResult.isHidden = false
    }

    @objc private func checkMicrophone() {
        if speechCheck != nil {
            endCheck("Microphone check stopped")
            update()
            return
        }
        guard settings()?.keepOpen == true, !editing, !settingsError,
              AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return }
        reset()
        let input = Microphone()
        do {
            try input.start()
            microphone = input
            speechCheck = SpeechCheck(now: now)
            checkItem.title = "Stop Microphone Check"
            checkResult.isHidden = true
            show("IR Mic", "Speak a sentence • quit disabled", remaining: 10)
        } catch {
            endCheck("Could not start microphone")
        }
    }

    // While checking, every tick returns before the automatic quit path.
    private func checkInput() {
        guard let result = speechCheck?.update(at: now, activity: microphone?.read() ?? .unavailable)
        else { return }
        switch result {
        case .listening(let seconds):
            show("IR Mic", "Speak a sentence • quit disabled", remaining: seconds)
        case .detected: endCheck("Mic check passed • speech detected")
        case .quiet: endCheck("Mic check • no speech detected")
        case .unavailable: endCheck("Mic check • input unavailable")
        }
    }

    func store(_ value: Settings) {
        do {
            try JSONEncoder().encode(value).write(to: config, options: .atomic)
            settingsError = false
            reset()
            update()
        } catch {
            reset()
            settingsError = true
            NSAlert(error: error).runModal()
        }
    }

    @objc func toggleHold() {
        guard var value = settings() else { return }
        value.keepOpen.toggle()
        store(value)
    }

    @objc func editInterval() {
        editing = true
        defer { editing = false; update() }
        reset()
        let alert = NSAlert()
        alert.messageText = "Silence interval in seconds"
        alert.informativeText = "Enter a positive whole number. Stop monitoring to protect ongoing Skydive work."
        let field = NSTextField(string: String(settings()?.seconds ?? 30))
        field.frame.size = NSSize(width: 220, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        alert.window.initialFirstResponder = field
        while alert.runModal() == .alertFirstButtonReturn {
            if let seconds = Int(field.stringValue.trimmingCharacters(in: .whitespaces)), seconds > 0 {
                store(Settings(seconds: seconds, keepOpen: settings()?.keepOpen ?? true))
                break
            }
            alert.informativeText = "Please enter a whole number greater than zero."
        }
    }

    func reset() {
        awaitingFirstSample = true
        speechCheck = nil
        checkItem.title = "Check Microphone (10s)"
        cutoff = nil
        microphone?.stop()
        microphone = nil
        policy = IdlePolicy(threshold: policy.threshold)
        retry = .distantPast
    }

    func show(_ label: String, _ state: String, remaining: Int? = nil, readiness: String = "pending") {
        item.button?.toolTip = "\(label) • \(state)"
        let cfg = settings()
        let checking = speechCheck != nil
        header.display(state, remaining: remaining, seconds: checking ? 10 : cfg?.seconds ?? 30,
                       held: cfg?.keepOpen ?? true, checking: checking)
        controlStatus.stringValue = (remaining.map { "\($0)s   " } ?? "") + state
        controlToggle.title = cfg?.keepOpen == true ? "Start Monitoring" : "Stop Monitoring"
        controlToggle.isEnabled = cfg != nil && !checking
        controlInterval.title = "Interval: \(cfg?.seconds ?? 30)s…"
        let visibility = menuState
        if !offeredControls, setupID != "none", ["monitoring", "standby", "stopped"].contains(readiness) {
            offeredControls = true
            if visibility != "onscreen" { showControls() }
        }
        let windowOpen = controls?.isVisible == true && controls?.isMiniaturized == false
        let line = "monitor=\(getpid()) setup=\(setupID) readiness=\(readiness) menu=\(visibility) window=\(windowOpen) opened=\(menuOpened) remaining=\(remaining.map(String.init) ?? "-") skydive=\(current?.pid ?? 0) seconds=\(cfg?.seconds ?? 0) keepOpen=\(cfg?.keepOpen ?? true) work=unknown state=\(state) last=\(lastEvent)"
        if line != lastStatus {
            do {
                try (line + "\n").write(to: directory.appendingPathComponent("status"), atomically: true, encoding: .utf8)
                lastStatus = line
            } catch { lastStatus = "" }
        }
    }

    @objc func update() {
        let auth = AVCaptureDevice.authorizationStatus(for: .audio)
        enable.isHidden = auth != .notDetermined || (!portable && settings()?.keepOpen == false)
        checkItem.isHidden = settings()?.keepOpen != true || auth != .authorized || settingsError
        restart.isHidden = microphone == nil || speechCheck != nil || settingsError
        if let old = pending, old.isTerminated {
            if sent {
                lastEvent += " observedExit-\(old.processIdentifier)-\(Int(Date().timeIntervalSince1970))"
            }
            sent = false
            pending = nil
        }
        guard let cfg = settings() else { reset(); show("IR ?", "Settings unavailable • held", readiness: "invalid"); return }
        guard !settingsError else { reset(); show("IR ?", "Save failed • held until settings are saved"); return }
        hold.title = cfg.keepOpen ? "Start Monitoring" : "Stop Monitoring"
        interval.title = "Set Silence Interval… (\(cfg.seconds)s)"
        if speechCheck != nil {
            if cfg.keepOpen && auth == .authorized { checkInput() }
            else { endCheck("Microphone check stopped") }
            return
        }
        guard !editing, !cfg.keepOpen else {
            reset()
            current = nil
            inputCheckStarted = nil
            show("IR Off", "Microphone off • automatic quit stopped", readiness: editing ? "pending" : "stopped")
            return
        }
        guard auth == .authorized else {
            reset()
            current = nil
            inputCheckStarted = nil
            inputChecked = false
            requestPermission(auth)
            return
        }
        if setupID != "none" && !inputChecked && !setupEnded {
            if (try? String(contentsOf: setupFile, encoding: .utf8)) == setupID {
                checkSetupInput()
                return
            }
            reset()
            setupEnded = true
        }
        let apps = instances()
        guard apps.count == 1, let receiver = apps.first, let id = snapshot(receiver).instance,
              receiver.bundleURL?.standardizedFileURL.path == expectedBundle,
              receiver.executableURL?.path == expectedBundle + "/Contents/MacOS/Skydive" else {
            reset()
            current = nil
            show("IR –", apps.isEmpty ? "Waiting for Skydive" : "Uncertain target",
                 readiness: apps.isEmpty && inputChecked ? "standby" : "pending")
            return
        }
        if current != id || policy.threshold != Double(cfg.seconds) {
            reset()
            current = id
            verified = Identity.matches(receiver, id)
            policy = IdlePolicy(threshold: Double(cfg.seconds))
        }
        guard verified else { reset(); show("IR ?", "Unverified Skydive signature • held"); return }
        guard pending == nil else {
            reset()
            show("IR –", sent ? "Awaiting normal exit • no retries" : "Quit refused • no retries")
            return
        }
        if microphone == nil {
            guard Date() >= retry else { return }
            do {
                let input = Microphone()
                try input.start()
                microphone = input
                show("IR …", "Starting local speech detection")
            } catch {
                retry = Date().addingTimeInterval(10)
                show("IR ?", "Audio startup failed")
            }
            return
        }
        let audio = microphone?.read() ?? .unavailable
        let status = policy.tick(id, at: now, audio: audio)
        if status != .review { cutoff = nil }
        switch status {
        case .unavailable, .waiting:
            if microphone?.needsRestart == true {
                reset()
                retry = Date().addingTimeInterval(10)
                show("IR ?", "Audio unavailable • retrying in 10s")
            } else if awaitingFirstSample {
                show("IR …", "Waiting for first audio classification")
            } else {
                show("IR ?", "Audio uncertain • timer reset")
            }
        case .monitoring(let elapsed):
            awaitingFirstSample = false
            let left = max(0, cfg.seconds - elapsed)
            let message = audio == .speech ? "Speech detected • timer reset"
                : left <= 5 ? "Stop Monitoring to prevent quit" : "Listening locally • seconds left"
            show("IR \(left)s", message, remaining: left, readiness: "monitoring")
        case .review:
            guard !menuOpen else { cutoff = nil; show("IR Held", "Deadline reached • menu open"); return }
            if cutoff == nil { cutoff = AVAudioTime.seconds(forHostTime: mach_absolute_time()) }
            guard let deadline = cutoff, let mic = microphone,
                  mic.confirmsSilence(through: deadline) else {
                show("IR …", "Checking speech through the deadline")
                return
            }
            let check = QuitCheck(status: status, processes: apps.map(snapshot), settings: cfg, work: .unknown)
            let decision = check.evaluate(for: id, recheck: {
                QuitCheck(status: settings() == cfg && mic.confirmsSilence(through: deadline)
                          && AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
                          ? status : .unavailable, processes: instances().map(snapshot), settings: cfg, work: .unknown)
            }, requestQuit: { candidate in
                guard snapshot(receiver) == candidate, Identity.matches(receiver, id),
                      settings() == cfg, !self.menuOpen, !self.editing,
                      mic.confirmsSilence(through: deadline) else { return false }
                self.pending = receiver
                self.sent = receiver.terminate()
                return self.sent
            })
            lastEvent = "\(decision.rawValue)-\(id.pid)-\(Int(Date().timeIntervalSince1970))"
            reset()
            show("IR –", decision.rawValue)
        }
    }
}

if CommandLine.arguments.contains("--stop-helper") {
    let installed = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Applications/IdleReview.app")
    let helpers = NSRunningApplication.runningApplications(withBundleIdentifier: "local.skydive.idlereview")
        .filter { $0.bundleURL?.standardizedFileURL.path == installed.path && !$0.isTerminated }
    if helpers.isEmpty {
        print("Installed Idle Review is already stopped.")
        exit(0)
    }
    guard helpers.count == 1, let helper = helpers.first, helper.isFinishedLaunching,
          helper.executableURL?.path == installed.appendingPathComponent("Contents/MacOS/IdleReview").path,
          helper.processIdentifier != getpid(), helper.terminate() else {
        print("Could not request a normal quit from the installed helper.")
        exit(1)
    }
    let limit = Date().addingTimeInterval(5)
    while !helper.isTerminated && Date() < limit {
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    }
    guard helper.isTerminated else { print("Helper exit unconfirmed."); exit(1) }
    print("Idle Review stopped until you run make start or log in again.")
} else if CommandLine.arguments.contains("--probe") {
    #if HAS_READ_ONLY_TAP
    if #available(macOS 27, *) {
        print("Audio path: read-only tap (macOS 27+)")
    } else {
        print("Audio path: standard tap (macOS 26)")
    }
    #else
    print("Audio path: standard tap (macOS 26 SDK compatibility)")
    #endif
    let apps = instances()
    let url = URL(fileURLWithPath: expectedBundle)
    if FileManager.default.fileExists(atPath: url.path) {
        print("Installed Skydive signature:", Identity.signedBundle(url) ? "verified" : "unverified")
    } else {
        print("Skydive not found at the supported location.")
    }
    let matches = apps.count == 1 && snapshot(apps[0]).instance.map { Identity.matches(apps[0], $0) } == true
    print("Skydive instances:", apps.count, "supported target:", matches)
} else if portable || Bundle.main.bundleURL.path == FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Applications/IdleReview.app").path {
    guard let bundleID = Bundle.main.bundleIdentifier,
          !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .contains(where: { $0.processIdentifier != getpid() && !$0.isTerminated }) else {
        print("Another copy is already running. Quit Idle Review before opening this build.")
        exit(1)
    }
    if portable {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let value = Settings(seconds: settings()?.seconds ?? 30, keepOpen: true)
            try JSONEncoder().encode(value).write(to: config, options: .atomic)
        } catch {
            print("Cannot prepare local settings:", error.localizedDescription)
            exit(1)
        }
    }
    let app = NSApplication.shared
    let monitor = Monitor()
    app.delegate = monitor
    withExtendedLifetime(monitor) { app.run() }
} else {
    print("Automatic quit requires the installed Idle Review bundle.")
}
