import SwiftUI

struct MenuSummary: View {
    let message: String
    let remaining: Int?
    let seconds: Int
    let held: Bool
    let checking: Bool

    private var accent: Color {
        if checking { return .blue }
        if held { return .secondary }
        if let remaining, remaining <= 5 { return .orange }
        return .teal
    }

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().stroke(accent.opacity(0.18), lineWidth: 4)
                if let remaining {
                    Circle()
                        .trim(from: 0, to: Double(remaining) / Double(max(seconds, 1)))
                        .stroke(accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(remaining)s")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                        .padding(5)
                } else {
                    Image(systemName: checking ? "waveform" : held ? "pause.fill" : "timer")
                        .font(.title2).foregroundStyle(accent)
                }
            }
            .frame(width: 52, height: 52)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(checking ? "Microphone check" : held ? "Monitoring stopped" : "Skydive auto-quit")
                    .font(.headline)
                Text(message).font(.callout).foregroundStyle(.secondary)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .frame(width: 310, height: 80)
        .accessibilityElement(children: .combine)
        .accessibilityValue(remaining.map { "\($0) seconds left" } ?? "")
    }
}

@MainActor
final class MenuHeader {
    let item = NSMenuItem()
    private let host = NSHostingView(rootView: MenuSummary(message: "Starting…", remaining: nil,
                                                           seconds: 60, held: true, checking: false))
    init() {
        host.frame.size = host.fittingSize
        item.view = host
    }

    func display(_ message: String, remaining: Int?, seconds: Int, held: Bool, checking: Bool) {
        host.rootView = MenuSummary(message: message, remaining: remaining, seconds: seconds,
                                    held: held, checking: checking)
    }
}
