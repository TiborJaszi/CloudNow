import SwiftUI

/// Every format, decoded by Apple TV or passed through to the soundbar.
struct FormatsView: View {
    @Environment(Results.self) private var results
    @State private var decoder = Decoder.appleTV
    @State private var opened: SoundTest?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 40) {
                    Choice(values: Decoder.allCases, selection: $decoder, title: \.title)
                    Text(decoder.explanation).font(.caption).foregroundStyle(.secondary)
                }
                ForEach(SoundTest.Family.allCases) { family in
                    Text(family.rawValue).font(.headline).foregroundStyle(Theme.sand).padding(.top, 16)
                    ForEach(SoundTest.all.filter { $0.family == family }) { test in
                        Button { opened = test } label: { row(test) }
                            .buttonStyle(PanelButton())
                            .disabled(!test.isAvailable(decoder))
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 60)
        }
        .scrollClipDisabled()
        .onAppear { opened = SoundTest.all.first { $0.id == LaunchOption.play } }
        .fullScreenCover(item: $opened) { PlayView(test: $0, decoder: decoder) }
    }

    private func row(_ test: SoundTest) -> some View {
        HStack(spacing: 30) {
            VStack(alignment: .leading, spacing: 6) {
                Text(test.name).font(.headline)
                Text(test.isAvailable(decoder) ? test.detail : test.whyNot).font(.caption).opacity(0.7)
            }
            Spacer()
            if let mark = results[Results.id(test, decoder)] {
                Label(mark.title, systemImage: mark.icon).font(.caption).foregroundStyle(mark.color)
                    .padding(.horizontal, 18).padding(.vertical, 8).background(Theme.ink, in: Capsule())
            } else if test.isAvailable(decoder) {
                Text("Soundbar should show: \(test.shows(decoder))").font(.caption).opacity(0.7)
            } else {
                Text("Not possible").font(.caption).opacity(0.7)
            }
        }
        .padding(24)
    }
}
