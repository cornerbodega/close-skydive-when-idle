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
func settings() -> Settings? {
    guard let data = try? Data(contentsOf: config),
          let value = try? JSONDecoder().decode(Settings.self, from: data), value.valid else { return nil }
    return value
}

@MainActor
final class Monitor: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let detail = NSMenuItem(), hold = NSMenuItem(), interval = NSMenuItem(), enable = NSMenuItem()
    var policy = IdlePolicy()
    var current: Instance?
    var pending: NSRunningApplication?
    var microphone: Microphone?
    var lastEvent = "started"
    var lastStatus = ""
    var editing = false
    var menuOpen = false
    var sent = false
    private var cutoff: Double?
    private var settingsError = false
    var retry = Date.distantPast

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.delegate = self
        if portable {
            menu.addItem(withTitle: "Local build • No login job", action: nil, keyEquivalent: "")
        }
        menu.addItem(detail)
        menu.addItem(withTitle: "Automatic quit can interrupt Skydive work", action: nil, keyEquivalent: "")
        for (entry,title,action) in [(hold,"Keep Open",#selector(toggleHold)),
                                     (interval,"Set Silence Interval…",#selector(editInterval)),
                                     (enable,"Enable Microphone…",#selector(authorize))] {
            entry.title = title
            entry.target = self
            entry.action = action
            menu.addItem(entry)
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Idle Review", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        RunLoop.main.add(Timer(timeInterval: 1, target: self, selector: #selector(update),
                               userInfo: nil, repeats: true), forMode: .common)
        update()
    }

    func menuWillOpen(_ menu: NSMenu) { menuOpen = true }
    func menuDidClose(_ menu: NSMenu) { menuOpen = false }

    @objc func authorize() { AVCaptureDevice.requestAccess(for: .audio) { _ in } }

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
        alert.informativeText = "Enter a positive whole number. Skydive can quit during work unless Keep Open is checked."
        let field = NSTextField(string: String(settings()?.seconds ?? 60))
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
        cutoff = nil
        microphone?.stop()
        microphone = nil
        policy = IdlePolicy(threshold: policy.threshold)
        retry = .distantPast
    }

    func show(_ label: String, _ state: String) {
        item.button?.title = label
        item.button?.toolTip = state
        detail.title = state
        let cfg = settings()
        let line = "monitor=\(getpid()) skydive=\(current?.pid ?? 0) seconds=\(cfg?.seconds ?? 0) keepOpen=\(cfg?.keepOpen ?? true) work=unknown state=\(state) last=\(lastEvent)"
        if line != lastStatus {
            try? (line + "\n").write(to: directory.appendingPathComponent("status"), atomically: true, encoding: .utf8)
            lastStatus = line
        }
    }

    @objc func update() {
        let apps = instances()
        let auth = AVCaptureDevice.authorizationStatus(for: .audio)
        enable.isHidden = auth != .notDetermined
        if let old = pending, old.isTerminated {
            if sent {
                lastEvent += " observedExit-\(old.processIdentifier)-\(Int(Date().timeIntervalSince1970))"
            }
            sent = false
            pending = nil
        }
        guard let cfg = settings() else { reset(); show("IR ?", "Settings unavailable • held"); return }
        guard !settingsError else { reset(); show("IR ?", "Save failed • held until settings are saved"); return }
        hold.state = cfg.keepOpen ? .on : .off
        interval.title = "Set Silence Interval… (\(cfg.seconds)s)"
        guard apps.count == 1, let receiver = apps.first, let id = snapshot(receiver).instance,
              receiver.bundleURL?.standardizedFileURL.path == expectedBundle,
              receiver.executableURL?.path == expectedBundle + "/Contents/MacOS/Skydive" else {
            reset()
            current = nil
            show("IR –", apps.isEmpty ? "Waiting for Skydive" : "Uncertain target")
            return
        }
        if current != id || policy.threshold != Double(cfg.seconds) {
            reset()
            current = id
            policy = IdlePolicy(threshold: Double(cfg.seconds))
        }
        guard !editing, !cfg.keepOpen else { reset(); show("IR Held", "Keep Open"); return }
        guard pending == nil else {
            reset()
            show("IR –", sent ? "Awaiting normal exit • no retries" : "Quit refused • no retries")
            return
        }
        guard auth == .authorized else {
            reset()
            show("IR ?", auth == .notDetermined ? "Microphone permission needed" : "Microphone access blocked")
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
        let status = policy.tick(id, at: AVAudioTime.seconds(forHostTime: mach_continuous_time()), audio: audio)
        if status != .review { cutoff = nil }
        switch status {
        case .unavailable, .waiting:
            if microphone?.needsRestart == true {
                reset()
                retry = Date().addingTimeInterval(10)
            }
            show("IR ?", "Audio uncertain • timer reset")
        case .monitoring(let elapsed):
            show("IR \(elapsed)/\(cfg.seconds)", audio == .speech ? "Speech detected" : "Monitoring • local microphone active")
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
                guard !receiver.isTerminated, snapshot(receiver) == candidate,
                      receiver.executableURL?.path == expectedBundle + "/Contents/MacOS/Skydive",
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

if CommandLine.arguments.contains("--probe") {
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
    let matches = apps.count == 1 && snapshot(apps[0]).instance != nil &&
        apps[0].bundleURL?.standardizedFileURL.path == expectedBundle &&
        apps[0].executableURL?.path == expectedBundle + "/Contents/MacOS/Skydive"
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
            let value = Settings(seconds: settings()?.seconds ?? 60, keepOpen: true)
            try JSONEncoder().encode(value).write(to: config, options: .atomic)
        } catch {
            print("Cannot prepare local settings:", error.localizedDescription)
            exit(1)
        }
    }
    let app = NSApplication.shared
    let monitor = Monitor()
    app.delegate = monitor
    app.run()
} else {
    print("Automatic quit requires the installed Idle Review bundle.")
}
