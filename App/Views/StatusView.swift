import SwiftUI
import UIKit

/// What this Apple TV sends out, in plain words.
struct StatusView: View {
    @Environment(SoundEngine.self) private var engine

    private var lines: [(String, String, String)] {
        let output = engine.output
        return [
            ("Connected to", output.routeName, output.isHDMI ? "HDMI: all tests work." : "Not HDMI: passthrough and some Atmos tests won't work."),
            ("Dolby Atmos", output.atmosAvailable.map { $0 ? "Available" : "Not available" } ?? "Unknown",
             output.atmosAvailable == false ? "Turn it on in Settings › Video and Audio › Audio Format." : "The soundbar tells Apple TV it can play Atmos."),
            ("HDMI right now", output.summary,
             output.isMAT ? "Dolby MAT is the box Apple TV puts Atmos in. The soundbar's own display has the last word."
                          : "Plain PCM. It changes to Dolby MAT while Atmos plays."),
            ("Eight-channel link", "\(HDMIOutput.session.maximumOutputNumberOfChannels) channels at most",
             "Raw TrueHD and DTS-HD need 8. Even then the soundbar must recognise the stream by itself."),
            ("Apple TV", "tvOS \(UIDevice.current.systemVersion)", "Atmos Tester \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")"),
        ]
    }

    var body: some View {
        VStack(spacing: 16) {
            ForEach(lines, id: \.0) { title, value, meaning in
                HStack(spacing: 40) {
                    Text(title).foregroundStyle(.secondary).frame(width: 360, alignment: .leading)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(value).font(.headline)
                        Text(meaning).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(28)
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: 20))
            }
            Spacer()
        }
        .focusable()
    }
}
