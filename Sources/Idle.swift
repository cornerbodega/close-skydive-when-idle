import Foundation

struct Instance: Equatable {
    let pid: Int32
    let launched: Date
}

enum Activity: Equatable {
    case unavailable, quiet, speech
}

// Audio continuity and classifier freshness are independent requirements.
struct SoundMeter {
    private var lastEnd: Double?
    private var classifiedEnd: Double?
    private var heard = false
    private var invalid = false
    private var received = false

    mutating func accept(start: Double, duration: Double, peak: Float) {
        guard start.isFinite, duration > 0, duration <= 0.5,
              peak.isFinite, peak > 0 else {
            invalid = true
            lastEnd = nil
            return
        }
        if let end = lastEnd, abs(start - end) > 0.05 { invalid = true }
        lastEnd = start + duration
        received = true
    }

    mutating func classify(end: Double, speech: Double, whisper: Double) {
        guard end.isFinite, (0...1).contains(speech), (0...1).contains(whisper) else {
            invalid = true
            return
        }
        if let prior = classifiedEnd, !(0.45...0.55).contains(end - prior) { invalid = true }
        classifiedEnd = end
        heard = heard || max(speech, whisper) >= 0.20
    }

    private func fresh(at now: Double) -> Bool {
        guard !invalid, let end = lastEnd,
              (-0.1...0.5).contains(now - end), let classifiedEnd,
              (-0.1...1.2).contains(now - classifiedEnd) else { return false }
        return true
    }

    mutating func read(at now: Double) -> Activity {
        defer { heard = false; invalid = false; received = false }
        guard received, fresh(at: now) else { return .unavailable }
        return heard ? .speech : .quiet
    }

    // Include a half-window beyond the cutoff so a word starting at the
    // deadline can appear inside an overlapping classification window.
    func confirmsSilence(through cutoff: Double, at now: Double) -> Bool {
        guard !heard, fresh(at: now), let classifiedEnd, let lastEnd else { return false }
        return min(lastEnd, classifiedEnd) >= cutoff + 0.5
    }
}

enum Status: Equatable {
    case waiting, unavailable, monitoring(Int), review
}

struct IdlePolicy {
    let threshold: Double
    init(threshold: Double = 60) { self.threshold = threshold }
    private var instance: Instance?
    private var since: Double?
    private var previous: Double?

    mutating func tick(_ app: Instance?, at now: Double,
                       audio: Activity) -> Status {
        guard let app else {
            self = IdlePolicy(threshold: threshold)
            return .waiting
        }
        guard now.isFinite, audio != .unavailable else {
            self = IdlePolicy(threshold: threshold)
            return .unavailable
        }
        let elapsed = now - (previous ?? now)
        if instance != app || elapsed <= 0 || elapsed > 2.5 || audio == .speech {
            since = now
        }
        previous = now
        instance = app
        let quiet = now - (since ?? now)
        // The speech deadline is independent of work and session state.
        return quiet >= threshold ? .review : .monitoring(Int(quiet))
    }
}
