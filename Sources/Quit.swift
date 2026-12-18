import Foundation

#if DUMMY_QUIT_TEST
let target = "local.idlereview.disposable"
let expectedBundle = URL(fileURLWithPath: "build/Disposable.app").standardizedFileURL.path
#else
let target = "com.openai.sky.dive"
let expectedBundle = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent(".codex/skydive/Skydive.app").standardizedFileURL.path
#endif

struct ProcessSnapshot: Equatable {
    let bundleID: String
    let path: String?
    let instance: Instance?
}

struct Settings: Codable, Equatable {
    var seconds: Int
    var keepOpen: Bool
    var valid: Bool { seconds > 0 }
}

enum Work { case unknown, busy }
enum QuitResult: String { case waiting, targetMismatch, held, busy, changed, requestSent, refused }

struct QuitCheck {
    let status: Status
    let processes: [ProcessSnapshot]
    let settings: Settings
    let work: Work

    func evaluate(for expected: Instance, recheck: () -> QuitCheck,
                  requestQuit: (ProcessSnapshot) -> Bool) -> QuitResult {
        guard status == .review else { return .waiting }
        guard settings.valid, !settings.keepOpen else { return .held }
        guard work != .busy else { return .busy }
        let matches = processes.filter { $0.bundleID == target }
        guard matches.count == 1, let candidate = matches.first,
              candidate.path == expectedBundle, candidate.instance == expected,
              expected.pid > 0 else { return .targetMismatch }
        let fresh = recheck()
        guard fresh.status == .review, fresh.settings == settings, fresh.work != .busy,
              fresh.processes.filter({ $0.bundleID == target }) == [candidate]
        else { return .changed }
        return requestQuit(candidate) ? .requestSent : .refused
    }
}
