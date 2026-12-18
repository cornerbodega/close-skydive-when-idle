import AVFoundation

// The fixture comes from macOS speech synthesis and never uses a microphone.
let file = try AVAudioFile(forReading: URL(fileURLWithPath: CommandLine.arguments[1]))
let format = file.processingFormat
let stream = try SpeechStream(format: format)
#if HAS_READ_ONLY_TAP
let modern = if #available(macOS 27, *) { try SpeechStream(format: format) } else { nil as SpeechStream? }
#endif
let chunk = AVAudioFrameCount(format.sampleRate / 4)
var frame: AVAudioFramePosition = 0
for _ in 0..<10 {
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk)!
    try file.read(into: buffer, frameCount: chunk)
    guard buffer.frameLength == chunk else { fatalError("Synthetic phrase too short") }
    // A small noise floor represents a live input during pauses.
    for channel in 0..<Int(format.channelCount) {
        for i in 0..<Int(chunk) { buffer.floatChannelData![channel][i] += 0.00001 }
    }
    let start = Double(frame) / format.sampleRate
    stream.submit(buffer, start: start)
    #if HAS_READ_ONLY_TAP
    if #available(macOS 27, *) {
        modern?.submit(AVReadOnlyAudioPCMBuffer(copying: buffer), start: start)
    }
    #endif
    frame += AVAudioFramePosition(chunk)
}
stream.finish()
let result = stream.read(at: Double(frame) / format.sampleRate)
print("Synthetic speech classification (macOS 26 PCM):", result)
if result != .speech { exit(1) }
#if HAS_READ_ONLY_TAP
if let modern {
    modern.finish()
    let readOnly = modern.read(at: Double(frame) / format.sampleRate)
    print("Synthetic speech classification (macOS 27 read-only PCM):", readOnly)
    if readOnly != .speech { exit(1) }
}
#endif
