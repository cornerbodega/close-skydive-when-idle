import AVFoundation
import SoundAnalysis
import Synchronization

func peakLevel(_ buffer: AVReadOnlyAudioPCMBuffer) -> Float {
    guard !buffer.format.isInterleaved else { return .nan }
    var peak: Float = 0
    for i in 0..<Int(buffer.format.channelCount) {
        guard case .float(let samples) = buffer.channelData(i) else { return .nan }
        for j in 0..<samples.count {
            let sample = samples[j]
            guard sample.isFinite else { return .nan }
            peak = max(peak, abs(sample))
        }
    }
    return peak
}

// Analyzer calls are serialized separately from the callback state.
// Callbacks never acquire the analyzer lock, including during shutdown.
final class SpeechStream: NSObject, SNResultsObserving, Sendable {
    private struct State {
        var meter = SoundMeter()
        var origin: Double?
        var nextFrame: AVAudioFramePosition = 0
        var failed = false
        var finished = false
    }

    private let analyzer: Mutex<SNAudioStreamAnalyzer>
    private let queue = DispatchQueue(label: "local.idlereview.analysis")
    private let capacity = DispatchSemaphore(value: 16)
    private let state = Mutex(State())

    init(format: AVAudioFormat) throws {
        analyzer = Mutex(SNAudioStreamAnalyzer(format: format))
        super.init()
        try analyzer.withLock { analyzer in
            let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
            guard Set(["speech", "whispering"]).isSubset(of: request.knownClassifications)
            else { throw CocoaError(.featureUnsupported) }
            request.windowDuration = CMTime(seconds: 1, preferredTimescale: 16000)
            request.overlapFactor = 0.5
            try analyzer.add(request, withObserver: self)
        }
    }

    func submit(_ buffer: AVReadOnlyAudioPCMBuffer, start: Double) {
        let peak = peakLevel(buffer)
        let rate = buffer.format.sampleRate
        state.withLock { state in
            guard !state.finished, !state.failed else { return }
            guard start.isFinite, rate > 0, capacity.wait(timeout: .now()) == .success else {
                state.failed = true
                return
            }
            if state.origin == nil { state.origin = start }
            let position = state.nextFrame
            state.nextFrame += AVAudioFramePosition(buffer.frameLength)
            state.meter.accept(start: start, duration: Double(buffer.frameLength) / rate, peak: peak)
            queue.async { [self] in
                defer { capacity.signal() }
                analyzer.withLock {
                    $0.analyze(AVAudioPCMBuffer(copying: buffer), atAudioFramePosition: position)
                }
            }
        }
    }

    func request(_ request: SNRequest, didProduce result: SNResult) {
        state.withLock { state in
            guard let result = result as? SNClassificationResult, let origin = state.origin,
                  let speech = result.classification(forIdentifier: "speech"),
                  let whisper = result.classification(forIdentifier: "whispering")
            else { state.failed = true; return }
            state.meter.classify(end: origin + result.timeRange.end.seconds,
                                 speech: speech.confidence, whisper: whisper.confidence)
        }
    }

    func request(_ request: SNRequest, didFailWithError error: Error) {
        state.withLock { $0.failed = true }
    }

    func read(at now: Double) -> Activity {
        state.withLock { $0.failed ? .unavailable : $0.meter.read(at: now) }
    }

    func confirmsSilence(through cutoff: Double, at now: Double) -> Bool {
        state.withLock { !$0.failed && !$0.finished && $0.meter.confirmsSilence(through: cutoff, at: now) }
    }

    func finish() {
        state.withLock { $0.finished = true }
        queue.sync {
            analyzer.withLock {
                $0.completeAnalysis()
                $0.removeAllRequests()
            }
        }
    }
}

final class Microphone {
    private let engine = AVAudioEngine()
    private var stream: SpeechStream?
    private var misses = 0
    var needsRestart: Bool { misses >= 5 }

    func start() throws {
        let node = engine.inputNode
        let format = node.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0,
              format.commonFormat == .pcmFormatFloat32, !format.isInterleaved
        else { throw CocoaError(.featureUnsupported) }
        let analysis = try SpeechStream(format: format)
        stream = analysis
        try node.installAudioTap(onBus: 0, bufferSize: 2048, format: nil) { buffer, time in
            analysis.submit(buffer, start: time.isHostTimeValid
                            ? AVAudioTime.seconds(forHostTime: time.hostTime) : .nan)
        }
        try engine.start()
    }

    func read() -> Activity {
        let result = engine.isRunning
            ? stream?.read(at: AVAudioTime.seconds(forHostTime: mach_absolute_time())) ?? .unavailable
            : .unavailable
        misses = result == .unavailable ? misses + 1 : 0
        return result
    }

    func confirmsSilence(through cutoff: Double) -> Bool {
        let now = AVAudioTime.seconds(forHostTime: mach_absolute_time())
        return engine.isRunning && stream?.confirmsSilence(through: cutoff, at: now) == true
    }

    func stop() {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        stream?.finish()
        stream = nil
    }
}
