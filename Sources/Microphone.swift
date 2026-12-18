import AVFoundation
import SoundAnalysis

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

final class SpeechStream: NSObject, SNResultsObserving {
    private let analyzer: SNAudioStreamAnalyzer
    private let queue = DispatchQueue(label: "local.idlereview.analysis")
    private let capacity = DispatchSemaphore(value: 16)
    private let lock = NSLock()
    private var meter = SoundMeter()
    private var origin: Double?
    private var nextFrame: AVAudioFramePosition = 0
    private var failed = false

    init(format: AVAudioFormat) throws {
        analyzer = SNAudioStreamAnalyzer(format: format)
        super.init()
        let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
        guard Set(["speech", "whispering"]).isSubset(of: request.knownClassifications)
        else { throw CocoaError(.featureUnsupported) }
        request.windowDuration = CMTime(seconds: 1, preferredTimescale: 16000)
        request.overlapFactor = 0.5
        try analyzer.add(request, withObserver: self)
    }

    func submit(_ buffer: AVReadOnlyAudioPCMBuffer, start: Double) {
        let peak = peakLevel(buffer)
        let rate = buffer.format.sampleRate
        lock.lock()
        guard start.isFinite, capacity.wait(timeout: .now()) == .success else {
            failed = true
            lock.unlock()
            return
        }
        if origin == nil { origin = start }
        // Sample counts give contiguous positions despite hardware clock jitter.
        let position = nextFrame
        nextFrame += AVAudioFramePosition(buffer.frameLength)
        meter.accept(start: start, duration: Double(buffer.frameLength) / rate, peak: peak)
        lock.unlock()
        queue.async { [weak self] in
            guard let self else { return }
            defer { capacity.signal() }
            analyzer.analyze(AVAudioPCMBuffer(copying: buffer), atAudioFramePosition: position)
        }
    }

    func request(_ request: SNRequest, didProduce result: SNResult) {
        lock.lock()
        defer { lock.unlock() }
        guard let result = result as? SNClassificationResult, let origin,
              let speech = result.classification(forIdentifier: "speech"),
              let whisper = result.classification(forIdentifier: "whispering")
        else { failed = true; return }
        meter.classify(end: origin + result.timeRange.end.seconds,
                       speech: speech.confidence, whisper: whisper.confidence)
    }

    func request(_ request: SNRequest, didFailWithError error: Error) {
        lock.lock()
        failed = true
        lock.unlock()
    }

    func read(at now: Double) -> Activity {
        lock.lock()
        defer { lock.unlock() }
        return failed ? .unavailable : meter.read(at: now)
    }

    func finish() {
        queue.sync { analyzer.completeAnalysis(); analyzer.removeAllRequests() }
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

    func stop() {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        stream?.finish()
        stream = nil
    }
}
