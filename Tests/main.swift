import AVFoundation

var checkSpeech = SpeechCheck(now: 0)
precondition(checkSpeech.update(at: 1, activity: .unavailable) == .listening(9))
precondition(checkSpeech.update(at: 2, activity: .quiet) == .listening(8))
precondition(checkSpeech.update(at: 3, activity: .speech) == .detected)
var checkQuiet = SpeechCheck(now: 0)
precondition(checkQuiet.update(at: 10, activity: .quiet) == .quiet)
var checkMissing = SpeechCheck(now: 0)
precondition(checkMissing.update(at: 10, activity: .unavailable) == .unavailable)
precondition(checkMissing.update(at: 60, activity: .speech) == .unavailable)
print("PASS microphone check detects speech, times out and rejects missing input")

let app = Instance(pid: 42, launched: Date(timeIntervalSince1970: 1))
let replacement = Instance(pid: 42, launched: Date(timeIntervalSince1970: 2))
precondition(IdlePolicy().threshold == 30)
var policy = IdlePolicy(threshold: 60)
@MainActor func tick(_ second: Int, _ audio: Activity = .quiet,
          _ instance: Instance? = app) -> Status {
    policy.tick(instance, at: Double(100 + second), audio: audio)
}
for t in 0..<60 { precondition(tick(t) == .monitoring(t)) }
precondition(tick(60) == .review)
precondition(tick(61, .speech) == .monitoring(0))
for t in 62...120 { precondition(tick(t) == .monitoring(t - 61)) }
precondition(tick(121) == .review)
precondition(tick(122) == .review)
precondition(tick(123, .unavailable) == .unavailable)
precondition(tick(124) == .monitoring(0))
precondition(policy.tick(app, at: .nan, audio: .quiet) == .unavailable)
precondition(tick(127) == .monitoring(0))
precondition(tick(200) == .monitoring(0))
precondition(tick(201, .quiet, replacement) == .monitoring(0))
precondition(tick(202, .quiet, nil) == .waiting)
precondition(tick(203) == .monitoring(0))
print("PASS speech deadline independent of Mac input, unknown signals, sleep, PID reuse and exit")

let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 2048)!
pcm.frameLength = 2048
for channel in 0...1 {
    for j in 0..<2048 { pcm.floatChannelData![channel][j] = 0.0001 }
}
@MainActor func peak() -> Float { TapSamples(pcm)?.peak ?? .nan }
let quiet = peak()
precondition(quiet == 0.0001)
pcm.floatChannelData![1][2047] = -0.1
precondition(peak() == 0.1)
let owned = TapSamples(pcm)!
pcm.floatChannelData![1][2047] = 0
let restored = owned.makeBuffer()!
precondition(restored.frameLength == pcm.frameLength && restored.format == format)
precondition(restored.floatChannelData![1][2047] == -0.1)
precondition(restored.floatChannelData![0][2047] == quiet)
pcm.floatChannelData![1][2047] = .nan
precondition(TapSamples(pcm) == nil)
pcm.floatChannelData![1][2047] = -0.1
#if HAS_READ_ONLY_TAP
if #available(macOS 27, *) {
    precondition(peakLevel(AVReadOnlyAudioPCMBuffer(copying: pcm)) == owned.peak)
}
#endif
print("PASS owned stereo samples survive tap buffer reuse and reject non-finite input")
var meter = SoundMeter()
meter.accept(start: 0, duration: 0.1, peak: peak())
meter.accept(start: 0.1, duration: 0.1, peak: quiet)
meter.classify(end: 0.2, speech: 0.3, whisper: 0)
precondition(meter.read(at: 0.2) == .speech)
meter.accept(start: 0.2, duration: 0.1, peak: quiet)
precondition(meter.read(at: 0.3) == .quiet)
precondition(meter.read(at: 0.4) == .unavailable)
meter.accept(start: 1, duration: 0.1, peak: quiet)
precondition(meter.read(at: 1.1) == .unavailable)
meter.accept(start: 1.1, duration: 0.1, peak: quiet)
precondition(meter.read(at: 2) == .unavailable)
for value: Float in [0, .nan, .infinity] {
    meter.accept(start: 2, duration: 0.1, peak: value)
    precondition(meter.read(at: 2.1) == .unavailable)
}
print("PASS synthetic stereo peaks, stale, discontinuous and invalid audio")
var labels = SoundMeter()
labels.accept(start: 0, duration: 0.5, peak: 0.9)
precondition(labels.read(at: 0.5) == .unavailable)
labels.accept(start: 0.5, duration: 0.5, peak: 0.9)
labels.classify(end: 1, speech: 0.01, whisper: 0.01)
precondition(labels.read(at: 1) == .quiet)
labels.accept(start: 1, duration: 0.5, peak: 0.001)
labels.classify(end: 1.5, speech: 0.01, whisper: 0.4)
precondition(labels.read(at: 1.5) == .speech)
labels.accept(start: 1.5, duration: 0.5, peak: 0.1)
labels.classify(end: 2, speech: .nan, whisper: 0)
precondition(labels.read(at: 2) == .unavailable)
print("PASS missing and invalid classifications, loud non-speech and quiet whisper")

// The deadline falls between analysis results. A delayed word must veto quit.
var boundary = SoundMeter()
for half in 1...60 {
    let end = Double(half) / 2
    boundary.accept(start: end - 0.5, duration: 0.5, peak: 0.03)
    if end >= 1 && end < 30 { boundary.classify(end: end, speech: 0, whisper: 0) }
}
precondition(boundary.read(at: 30) == .quiet)
precondition(!boundary.confirmsSilence(through: 30, at: 30))
var uninterrupted = boundary
boundary.classify(end: 30, speech: 0.97, whisper: 0)
boundary.accept(start: 30, duration: 0.5, peak: 0.03)
boundary.classify(end: 30.5, speech: 0, whisper: 0)
precondition(!boundary.confirmsSilence(through: 30, at: 30.5))
precondition(boundary.read(at: 30.5) == .speech)
uninterrupted.classify(end: 30, speech: 0, whisper: 0)
precondition(!uninterrupted.confirmsSilence(through: 30, at: 30))
uninterrupted.accept(start: 30, duration: 0.5, peak: 0.03)
uninterrupted.classify(end: 30.5, speech: 0, whisper: 0)
precondition(uninterrupted.confirmsSilence(through: 30, at: 30.5))
precondition(!uninterrupted.confirmsSilence(through: 30, at: 32))
uninterrupted.accept(start: 30.5, duration: 0.5, peak: 0.04)
uninterrupted.classify(end: 31, speech: 0, whisper: 0.75)
precondition(!uninterrupted.confirmsSilence(through: 30, at: 31))
print("PASS late deadline speech, overlapping confirmation, stale audio and last-moment whisper")

let mono = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
let tone = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: 4000)!
tone.frameLength = 4000
for j in 0..<4000 {
    tone.floatChannelData![0][j] = 0.15 * sin(Float(j) * 2 * .pi * 440 / 16000)
}
let stream = try SpeechStream(format: mono)
for j in 0..<8 {
    stream.submit(tone, start: Double(j) / 4)
}
stream.finish()
let actual = stream.read(at: 2)
print("Apple Sound Analysis synthetic 440 Hz tone:", actual)
if actual != .quiet { exit(1) }

let sky = ProcessSnapshot(bundleID: "com.openai.sky.dive", path: expectedBundle, instance: app)
let host = ProcessSnapshot(bundleID: "com.openai.codex", path: "/Applications/ChatGPT.app",
                           instance: Instance(pid: 99, launched: app.launched))
let agent = ProcessSnapshot(bundleID: "example.agent", path: nil,
                            instance: Instance(pid: 77, launched: app.launched))
let restarted = ProcessSnapshot(bundleID: target, path: expectedBundle, instance: replacement)
let other = ProcessSnapshot(bundleID: target, path: "/elsewhere/Skydive.app", instance: app)
let cfg = Settings(seconds: 30, keepOpen: false)
let held = Settings(seconds: 30, keepOpen: true)
func check(_ group: [ProcessSnapshot] = [host, sky, agent], _ settings: Settings = cfg,
           _ status: Status = .review, _ work: Work = .unknown) -> QuitCheck {
    QuitCheck(status: status, processes: group, settings: settings, work: work)
}
var requests = [ProcessSnapshot]()
@MainActor func run(_ first: QuitCheck, _ fresh: QuitCheck? = nil) -> QuitResult {
    first.evaluate(for: app, recheck: { fresh ?? first }, requestQuit: {
        requests.append($0)
        return true
    })
}
precondition(run(check([sky], held)) == .held)
precondition(run(check([sky], cfg, .review, .busy)) == .busy)
for group in [[], [host, agent], [sky, restarted], [other], [restarted]] {
    precondition(run(check(group)) == .targetMismatch)
    precondition(run(check(), check(group)) == .changed)
}
for next in [check([sky], held), check([sky], cfg, .unavailable), check([sky], cfg, .review, .busy),
             check([sky], Settings(seconds: 76, keepOpen: false))] {
    precondition(run(check(), next) == .changed)
}
precondition(requests.isEmpty)
for seconds in [1, 17, 30, 60, 121] {
    let value = Settings(seconds: seconds, keepOpen: false)
    var timer = IdlePolicy(threshold: Double(seconds))
    for t in 0...seconds {
        let s = timer.tick(app, at: Double(t), audio: .quiet)
        precondition(run(check([host, sky, agent], value, s)) == (t == seconds ? .requestSent : .waiting))
    }
}
precondition(requests == Array(repeating: sky, count: 5))
print("PASS adjustable deadlines, stopped monitoring, unknown work, busy veto, identity and separate agents")

for seconds in [-1, 0] {
    precondition(run(check([sky], Settings(seconds: seconds, keepOpen: false))) == .held)
}
print("PASS invalid intervals block dispatch")
