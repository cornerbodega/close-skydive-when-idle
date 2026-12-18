import Foundation

// An explicit microphone check can only report a result. It has no quit target.
struct SpeechCheck {
    enum Result: Equatable {
        case listening(Int), detected, quiet, unavailable
    }

    private let until: Double
    private var hasInput = false

    init(now: Double) { until = now + 10 }

    mutating func update(at now: Double, activity: Activity) -> Result {
        guard now.isFinite, until.isFinite, now <= until + 1 else { return .unavailable }
        if activity == .speech { return .detected }
        if activity == .quiet { hasInput = true }
        if now >= until { return hasInput && activity != .unavailable ? .quiet : .unavailable }
        return .listening(Int(ceil(until - now)))
    }
}
