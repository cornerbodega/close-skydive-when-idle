import AVFoundation
import SoundAnalysis
import Synchronization

#if HAS_READ_ONLY_TAP
@available(macOS 27, *)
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
#endif

// The macOS 26 tap can reuse its buffer as soon as the callback returns.
// Copy only valid frames into owned memory before handing them to the queue.
struct TapSamples: Sendable {
    let rate: Double
    let frames: Int
    let channels: [[Float]]
    let peak: Float

    init?(_ buffer: AVAudioPCMBuffer) {
        let format = buffer.format
        guard format.commonFormat == .pcmFormatFloat32, !format.isInterleaved,
              format.channelCount > 0, format.sampleRate > 0, buffer.frameLength > 0,
              let data = buffer.floatChannelData else { return nil }
        rate = format.sampleRate
        frames = Int(buffer.frameLength)
        var copies: [[Float]] = []
        var level: Float = 0
        for i in 0..<Int(format.channelCount) {
            let samples = UnsafeBufferPointer(start: data[i], count: frames)
            for value in samples {
                guard value.isFinite else { return nil }
                level = max(level, abs(value))
            }
            copies.append(Array(samples))
        }
        channels = copies
        peak = level
    }

    func makeBuffer() -> AVAudioPCMBuffer? {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate,
                                         channels: AVAudioChannelCount(channels.count)),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let data = buffer.floatChannelData else { return nil }
        buffer.frameLength = AVAudioFrameCount(frames)
        for (index, samples) in channels.enumerated() {
            data[index].update(from: samples, count: frames)
        }
        return buffer
    }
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
        // Keep the analyzer's format private to its synchronization domain.
        guard let input = AVAudioFormat(standardFormatWithSampleRate: format.sampleRate,
                                        channels: format.channelCount) else {
            throw CocoaError(.featureUnsupported)
        }
        analyzer = Mutex(SNAudioStreamAnalyzer(format: input))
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

    #if HAS_READ_ONLY_TAP
    @available(macOS 27, *)
    func submit(_ buffer: AVReadOnlyAudioPCMBuffer, start: Double) {
        enqueue(start: start, rate: buffer.format.sampleRate, frames: buffer.frameLength,
                peak: peakLevel(buffer)) { AVAudioPCMBuffer(copying: buffer) }
    }
    #endif

    func submit(_ buffer: AVAudioPCMBuffer, start: Double) {
        guard let samples = TapSamples(buffer) else {
            state.withLock { $0.failed = true }
            return
        }
        enqueue(start: start, rate: samples.rate, frames: samples.frames, peak: samples.peak) {
            samples.makeBuffer()
        }
    }

    private func enqueue(start: Double, rate: Double, frames: Int, peak: Float,
                         makeBuffer: @escaping @Sendable () -> sending AVAudioPCMBuffer?) {
        state.withLock { state in
            guard !state.finished, !state.failed else { return }
            guard start.isFinite, rate > 0, capacity.wait(timeout: .now()) == .success else {
                state.failed = true
                return
            }
            if state.origin == nil { state.origin = start }
            let position = state.nextFrame
            state.nextFrame += AVAudioFramePosition(frames)
            state.meter.accept(start: start, duration: Double(frames) / rate, peak: peak)
            queue.async { [self] in
                defer { capacity.signal() }
                analyzer.withLock { analyzer in
                    guard let buffer = makeBuffer() else {
                        self.state.withLock { $0.failed = true }
                        return
                    }
                    analyzer.analyze(buffer, atAudioFramePosition: position)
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
        try Self.installTap(on: node, analysis: analysis)
        try engine.start()
    }

    static func installTap(on node: AVAudioNode, analysis: SpeechStream) throws {
        #if HAS_READ_ONLY_TAP
        if #available(macOS 27, *) {
            try node.installAudioTap(onBus: 0, bufferSize: 2048, format: nil) { buffer, time in
                analysis.submit(buffer, start: time.isHostTimeValid
                                ? AVAudioTime.seconds(forHostTime: time.hostTime) : .nan)
            }
            return
        }
        #endif
        node.installTap(onBus: 0, bufferSize: 2048, format: nil) { buffer, time in
            analysis.submit(buffer, start: time.isHostTimeValid
                            ? AVAudioTime.seconds(forHostTime: time.hostTime) : .nan)
        }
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
