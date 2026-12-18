import AVFoundation

// The fixture comes from macOS speech synthesis and never uses a microphone.
let file = try AVAudioFile(forReading: URL(fileURLWithPath: CommandLine.arguments[1]))
let format = file.processingFormat
let stream = try SpeechStream(format: format)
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
    stream.submit(AVReadOnlyAudioPCMBuffer(copying: buffer), start: Double(frame) / format.sampleRate)
    frame += AVAudioFramePosition(chunk)
}
stream.finish()
let result = stream.read(at: Double(frame) / format.sampleRate)
print("Synthetic speech classification:", result)
if result != .speech { exit(1) }
