import AppKit
import SaywrightCore
import SwiftUI

private extension Indicator {
    var isRecording: Bool { if case .recording = self { true } else { false } }
}

/// What the voice indicator draws.
@MainActor @Observable final class IndicatorModel {
    static let barCount = 14
    var state = Indicator.hidden
    var levels = Array(repeating: 0.0, count: barCount)
    var startedAt = Date.now

    func push(_ level: Double) { levels = levels.dropFirst() + [level] }

    func show(_ new: Indicator) {
        if new.isRecording, !state.isRecording {
            startedAt = .now
            levels = Array(repeating: 0, count: Self.barCount)
        }
        state = new
    }
}

/// Speech becoming text: bars follow the voice, then lie down into lines of prose.
struct VoiceIndicatorView: View {
    private static let balloon = UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 18, bottomTrailingRadius: 5, topTrailingRadius: 18)
    let model: IndicatorModel

    var body: some View {
        HStack(spacing: 10) {
            switch model.state {
            case .hidden:
                EmptyView()
            case .recording(let locked, let mode):
                VoiceBars(levels: model.levels)
                TimelineView(.periodic(from: model.startedAt, by: 1)) { context in
                    Text(elapsed(until: context.date)).monospacedDigit().foregroundStyle(.white.opacity(0.75))
                }
                if let mode {
                    Image(systemName: mode == .structured ? "list.bullet" : "text.alignleft").font(.system(size: 11)).foregroundStyle(Ink.voice)
                }
                if locked { Image(systemName: "lock.fill").font(.system(size: 10)).foregroundStyle(Ink.voice) }
            case .processing:
                ProseLines()
            case .inserted:
                Image(systemName: "checkmark").foregroundStyle(Ink.voice)
            case .insertedOriginal(let reason):
                Image(systemName: "checkmark").foregroundStyle(Ink.voice)
                message("Inserted as heard. \(reason)")
            case .failed(let reason):
                Image(systemName: "exclamationmark").foregroundStyle(Ink.alert)
                message(reason)
            }
        }
        .font(.system(size: 12, weight: .medium, design: .rounded))
        .padding(.horizontal, 14)
        .frame(minWidth: 48, minHeight: 36)
        .background(Ink.paper, in: Self.balloon)
        .overlay { Self.balloon.stroke(Ink.voice.opacity(0.45), lineWidth: 1) } // keeps its edge on a dark terminal
        .fixedSize()
        .padding(12)
        .shadow(color: .black.opacity(0.3), radius: 8, y: 3)
    }

    private func message(_ text: String) -> some View {
        Text(text).foregroundStyle(.white).lineLimit(1)
    }

    private func elapsed(until date: Date) -> String {
        let seconds = max(0, Int(date.timeIntervalSince(model.startedAt)))
        return "\(seconds / 60):" + String(format: "%02d", seconds % 60)
    }
}

private enum Ink {
    static let paper = Color(red: 0.09, green: 0.11, blue: 0.16)
    /// A vivid purple, light enough to read on the dark balloon.
    static let voice = Color(red: 0.69, green: 0.32, blue: 1.0)
    static let deepVoice = Color(red: 0.51, green: 0.04, blue: 0.82)
    static let alert = Color(red: 1.0, green: 0.45, blue: 0.38)
}

private struct VoiceBars: View {
    let levels: [Double]
    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(levels.indices, id: \.self) { index in
                Capsule().fill(Ink.deepVoice.mix(with: Ink.voice, by: Double(index) / Double(levels.count)))
                    .frame(width: 3, height: 3 + 19 * pow(levels[index], 1.6))
            }
        }
        .frame(height: 22)
        .animation(.linear(duration: 0.08), value: levels)
    }
}

private struct ProseLines: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let widths: [CGFloat] = [30, 38, 20]

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Self.widths.indices, id: \.self) { index in
                    Capsule().fill(Ink.voice)
                        .frame(width: Self.widths[index], height: 3)
                        .opacity(reduceMotion ? 0.8 : 0.35 + 0.65 * max(0, sin(time * 5 - Double(index) * 0.9)))
                }
            }
            .frame(width: 38, alignment: .leading)
        }
    }
}

/// Where the indicator goes: centered at the bottom of the part of the screen that the menu bar and the Dock leave free.
func indicatorFrame(for size: NSSize, in area: NSRect) -> NSRect {
    NSRect(x: (area.midX - size.width / 2).rounded(), y: area.minY + 8, width: size.width, height: size.height)
}

/// The indicator's window: bottom center, above everything, and never focused.
@MainActor final class VoiceIndicator {
    private let model = IndicatorModel()
    private let panel: NSPanel
    private var hiding: Task<Void, Never>?

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
    }

    func push(level: Double) { model.push(level) }

    func show(_ state: Indicator) {
        hiding?.cancel()
        model.show(state)
        let visibleFor: Duration
        switch state {
        case .hidden:
            panel.orderOut(nil)
            return
        case .recording, .processing: visibleFor = .zero
        case .inserted: visibleFor = .seconds(1)
        case .insertedOriginal, .failed: visibleFor = .seconds(4)
        }
        place()
        panel.orderFrontRegardless()
        guard visibleFor > .zero else { return }
        hiding = Task {
            try? await Task.sleep(for: visibleFor)
            if !Task.isCancelled { show(.hidden) }
        }
    }

    /// The size changes with the state, so the view is measured again each time.
    private func place() {
        let view = NSHostingView(rootView: VoiceIndicatorView(model: model))
        panel.contentView = view
        let size = view.fittingSize
        // The screen with the focused window, or the main one.
        guard let area = NSScreen.main?.visibleFrame else { return }
        panel.setFrame(indicatorFrame(for: size, in: area), display: true)
    }
}

/// Draws every state to PNG files, for the README and to check the design without recording.
@MainActor func renderIndicator(to folder: URL) throws {
    let states: [(String, Indicator)] = [
        ("recording", .recording(locked: false)), ("locked", .recording(locked: true)), ("structured", .recording(locked: true, mode: .structured)), ("processing", .processing),
        ("inserted", .inserted), ("inserted-original", .insertedOriginal("The LLM took too long")), ("failed", .failed("No speech heard")),
    ]
    for (name, state) in states {
        let model = IndicatorModel()
        model.show(state)
        model.startedAt = .now.addingTimeInterval(-7)
        model.levels = [0.3, 0.45, 0.7, 0.85, 0.6, 0.4, 0.65, 0.95, 0.8, 0.5, 0.35, 0.6, 0.75, 0.5]
        let renderer = ImageRenderer(content: VoiceIndicatorView(model: model))
        renderer.scale = 4
        guard let image = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { continue }
        try png.write(to: folder.appending(path: "indicator-\(name).png"))
    }
}
