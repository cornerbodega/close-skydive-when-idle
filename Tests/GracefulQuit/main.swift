import AppKit

#if !DUMMY_QUIT_TEST
#error("Compile only with the disposable target")
#endif

func require(_ value: Bool, _ reason: String) {
    if !value { print("FAIL", reason); exit(1) }
}

func pump(_ seconds: Double) {
    RunLoop.current.run(until: Date().addingTimeInterval(seconds))
}

let bundle = URL(fileURLWithPath: expectedBundle)
let executable = bundle.appendingPathComponent("Contents/MacOS/Disposable")
require(target == "local.idlereview.disposable" &&
        Bundle(url: bundle)?.bundleIdentifier == target &&
        executable.resolvingSymlinksInPath().path == executable.path, "unexpected fixture")

let child = Process()
let nonce = UUID().uuidString
let output = Pipe()
child.executableURL = executable
child.arguments = [nonce]
child.standardOutput = output
try child.run()

// Only this direct child can receive the request. Never select by process name.
let pid = child.processIdentifier
// Direct children can lack a Launch Services date. Bind the fixture to its
// kernel start time in addition to the retained Process and AppKit handles.
func startDate() -> Date? {
    var name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.size
    guard sysctl(&name, 4, &info, &size, nil, 0) == 0,
          size == MemoryLayout<kinfo_proc>.size else { return nil }
    let start = info.kp_proc.p_starttime
    guard start.tv_sec > 0 else { return nil }
    return Date(timeIntervalSince1970: Double(start.tv_sec) + Double(start.tv_usec) / 1e6)
}
func ready() -> NSRunningApplication? {
    guard child.isRunning, let app = NSRunningApplication(processIdentifier: pid),
          app.bundleIdentifier == target, app.bundleURL?.path == expectedBundle,
          app.executableURL?.path == executable.path, app.isFinishedLaunching,
          !app.isTerminated else { return nil }
    return app
}
for _ in 0..<100 {
    if ready() != nil { break }
    pump(0.05)
}
guard let receiver = ready(), let launch = startDate() else {
    let info = NSRunningApplication(processIdentifier: pid)
    print("child status", child.isRunning, info?.bundleIdentifier as Any, info?.bundleURL as Any,
          info?.executableURL as Any, info?.isFinishedLaunching as Any, info?.launchDate as Any)
    print("FAIL could not establish disposable child identity")
    exit(1)
}
let id = Instance(pid: pid, launched: launch)
let process = ProcessSnapshot(bundleID: target, path: expectedBundle, instance: id)
let cfg = Settings(seconds: 30, keepOpen: false)
var requests = 0

func stillSame() -> Bool {
    guard let now = ready() else { return false }
    return now.isEqual(receiver) && startDate() == launch && !receiver.isTerminated
}

@MainActor func attempt(_ work: Work, changed: Bool = false, held: Bool = false) -> QuitResult {
    var settings = cfg
    settings.keepOpen = held
    var policy = IdlePolicy(threshold: Double(settings.seconds))
    var result = QuitResult.waiting
    for second in 0...settings.seconds {
        let status = policy.tick(id, at: Double(second), audio: .quiet)
        let check = QuitCheck(status: status, processes: [process], settings: settings, work: work)
        result = check.evaluate(for: id, recheck: {
            let replacement = Instance(pid: pid, launched: launch.addingTimeInterval(1))
            let fresh = ProcessSnapshot(bundleID: target, path: expectedBundle,
                                        instance: changed ? replacement : id)
            return QuitCheck(status: status, processes: stillSame() ? [fresh] : [], settings: settings, work: work)
        }, requestQuit: { candidate in
            requests += 1
            guard candidate == process, stillSame() else { return false }
            return receiver.terminate()
        })
        if second < settings.seconds { require(result == .waiting && requests == 0, "premature request") }
    }
    return result
}

for (work, changed, expected) in [(Work.busy, false, QuitResult.busy),
                                  (.unknown, false, .held),
                                  (.unknown, true, .changed)] {
    require(attempt(work, changed: changed, held: expected == .held) == expected, "unexpected gate decision")
    pump(0.4)
    require(requests == 0 && stillSame(), "fixture lost during blocked case")
    print("PASS", expected.rawValue, "at 30s, requests=0, child alive", pid)
}
require(attempt(.unknown) == .requestSent && requests == 1, "normal quit request failed")
for _ in 0..<100 {
    if !child.isRunning && receiver.isTerminated { break }
    pump(0.05)
}
require(!child.isRunning && receiver.isTerminated, "exit not observed")
child.waitUntilExit()
require(child.terminationReason == .exit && child.terminationStatus == 0, "abnormal exit")
let marker = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
require(marker.contains("willTerminate " + nonce), "missing AppKit termination callback")
print("PASS unknown work at 30s, requests=1, willTerminate, isTerminated, exit=0, child", pid)
