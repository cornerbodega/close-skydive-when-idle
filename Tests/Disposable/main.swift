import AppKit

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationWillTerminate(_ notification: Notification) {
        print("willTerminate", CommandLine.arguments[1])
        fflush(stdout)
    }
}

guard CommandLine.arguments.count == 2, UUID(uuidString: CommandLine.arguments[1]) != nil
else { exit(2) }
let app = NSApplication.shared
let delegate = Delegate()
app.delegate = delegate
// A failed test leaves no resident process. Timeout is a distinct failure exit.
DispatchQueue.global().asyncAfter(deadline: .now() + 20) { exit(70) }
app.run()
