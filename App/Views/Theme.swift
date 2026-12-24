import SwiftUI

enum Theme {
    static let sage = Color(red: 0.62, green: 0.72, blue: 0.56)
    static let sand = Color(red: 0.91, green: 0.84, blue: 0.72)
    static let terracotta = Color(red: 0.83, green: 0.49, blue: 0.36)
    static let ink = Color(red: 0.09, green: 0.085, blue: 0.075)
    static let panel = Color.white.opacity(0.07)

    static let background = LinearGradient(
        colors: [Color(red: 0.17, green: 0.165, blue: 0.14), ink], startPoint: .top, endPoint: .bottom)
}

extension Results.Mark {
    var color: Color { self == .good ? Theme.sage : Theme.terracotta }
    var icon: String {
        switch self {
        case .good: "checkmark.circle.fill"
        case .wrong: "exclamationmark.triangle.fill"
        case .noise: "waveform.badge.exclamationmark"
        case .silent: "speaker.slash.fill"
        }
    }
}

/// A flat row or pill that fills with sand when focused.
struct PanelButton: ButtonStyle {
    var selected = false
    var radius: CGFloat = 20

    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, selected: selected, radius: radius) }

    private struct Face: View {
        let configuration: Configuration
        let selected: Bool
        let radius: CGFloat
        @Environment(\.isFocused) private var focused
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .foregroundStyle(focused ? Theme.ink : .white)
                .background(focused ? Theme.sand : selected ? Theme.sage.opacity(0.35) : Theme.panel,
                            in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .scaleEffect(configuration.isPressed ? 0.98 : focused ? 1.02 : 1)
                .opacity(enabled ? 1 : 0.45)
                .animation(.easeOut(duration: 0.15), value: focused)
        }
    }
}

/// A row of choices, one of them on.
struct Choice<Value: Hashable & Identifiable>: View {
    let values: [Value]
    @Binding var selection: Value
    let title: (Value) -> String

    var body: some View {
        HStack(spacing: 16) {
            ForEach(values) { value in
                Button { selection = value } label: {
                    Text(title(value)).font(.callout.weight(.semibold)).padding(.horizontal, 30).padding(.vertical, 14)
                }
                .buttonStyle(PanelButton(selected: value == selection, radius: 40))
            }
        }
        .focusSection()
    }
}

/// What goes out over HDMI right now, as a verdict.
struct OutputBadge: View {
    @Environment(SoundEngine.self) private var engine

    var body: some View {
        HStack(spacing: 14) {
            Circle().fill(engine.output.isMAT ? Theme.sage : Theme.sand.opacity(0.5)).frame(width: 14, height: 14)
            Text("HDMI now: \(engine.output.summary)").monospacedDigit()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .animation(.default, value: engine.output)
    }
}

/// The engine's state in one line, for under a picture or a title.
struct EngineLine: View {
    @Environment(SoundEngine.self) private var engine
    var idle = ""

    var body: some View {
        switch engine.state {
        case .idle, .finished: Text(idle).foregroundStyle(.secondary)
        case .preparing(let what): HStack(spacing: 16) { ProgressView(); Text(what) }.foregroundStyle(Theme.sand)
        case .playing: Text(engine.speaker?.hint ?? "Playing").foregroundStyle(.secondary)
        case .failed(let why): Label(why, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.terracotta)
        }
    }
}
