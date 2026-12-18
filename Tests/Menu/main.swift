import SwiftUI

// Render representative states without opening a window or accessing the mic.
let preview = VStack(spacing: 0) {
    MenuSummary(message: "Microphone off • automatic quit stopped", remaining: nil,
                seconds: 60, held: true, checking: false)
    Divider()
    MenuSummary(message: "Speak a sentence • quit disabled", remaining: 8,
                seconds: 10, held: true, checking: true)
    Divider()
    MenuSummary(message: "Listening locally • seconds left", remaining: 21,
                seconds: 30, held: false, checking: false)
    Divider()
    MenuSummary(message: "Stop Monitoring to prevent quit", remaining: 4,
                seconds: 30, held: false, checking: false)
}.frame(width: 310).background(Color(nsColor: .windowBackgroundColor))
let render = ImageRenderer(content: preview)
render.scale = 2
guard let image = render.cgImage, image.width == 620, image.height >= 640 else {
    fatalError("Missing or clipped menu preview")
}
let bytes = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
try bytes.write(to: URL(fileURLWithPath: "build/menu.png"))
print("PASS menu preview rendered to build/menu.png")
