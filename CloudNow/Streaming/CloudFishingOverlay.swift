import Foundation
import Observation
import os
import SwiftUI

private nonisolated let fishingOverlayLog = Logger(subsystem: "com.owenselles.CloudNow2", category: "FishingOverlay")

/// The home fishing server's overlay: while it fishes this Apple TV's game and the overlay is
/// turned on (pause menu, or the fishing page), a small panel with the run's gold per hour, its
/// gold per two minutes and its five most valuable catches. Its box comes from the server as
/// parts of the screen (dragged on the fishing page; by default over WoW's chat). Polled from the
/// home server's `/game/overlay?game=<title>` (the address Share Video uses), which answers `{}`
/// for other games.
@MainActor
@Observable
final class CloudFishingOverlay {
    struct Settings: Decodable, Equatable {
        let on: Bool
        let x: Double
        let y: Double
        let w: Double
        let h: Double
    }

    struct Catch: Decodable, Equatable, Identifiable {
        let name: String
        let count: Int
        let value: Double
        let quality: String?
        let icon: String?
        var id: String { name }

        /// Wowhead's icon of the item (the fishing page uses the same).
        var iconURL: URL? {
            icon.flatMap { URL(string: "https://wow.zamimg.com/images/wow/icons/medium/\($0).jpg") }
        }
    }

    struct Run: Decodable, Equatable {
        let phase: String
        let minutes: Int
        let caught: Int
        let gold: Double
        let goldPerHour: Double?
        let top: [Catch]
        let bars: [Double]
        let barMinutes: Int
        let place: String?
        let zone: String?

        var paused: Bool { phase == "paused" }
    }

    private struct Answer: Decodable {
        let settings: Settings?
        let run: Run?
    }

    private static let pollInterval: Duration = .seconds(2)

    private(set) var settings: Settings?
    private(set) var run: Run?

    /// Shown only when turned on and this TV is fished.
    var visible: Bool { settings?.on == true && run != nil }

    @ObservationIgnored private let game: String
    @ObservationIgnored private let session = URLSession(configuration: .ephemeral)

    init(game: String) {
        self.game = game
    }

    /// Polls until the task is cancelled (the stream view goes away).
    func poll() async {
        guard let url = endpoint else { return }
        while !Task.isCancelled {
            do {
                let (data, _) = try await session.data(for: URLRequest(url: url, timeoutInterval: 4))
                let answer = try JSONDecoder().decode(Answer.self, from: data)
                if answer.settings != settings { settings = answer.settings }
                if answer.run != run { run = answer.run }
            } catch {
                fishingOverlayLog.debug("Fishing overlay not loaded: \(error.localizedDescription, privacy: .public)")
                run = nil
            }
            try? await Task.sleep(for: Self.pollInterval)
        }
    }

    private var endpoint: URL? {
        let address = UserDefaults.standard.string(forKey: CloudVideoShare.addressDefaultsKey) ?? CloudVideoShare.defaultAddress
        guard var components = URLComponents(string: address.trimmingCharacters(in: .whitespaces)) else { return nil }
        components.scheme = components.scheme == "wss" ? "https" : "http"
        components.path = "/game/overlay"
        components.queryItems = [URLQueryItem(name: "game", value: game)]
        return components.url
    }
}

/// The panel, laid over the video in the box the server gives (parts of the screen).
struct CloudFishingOverlayView: View {
    let model: CloudFishingOverlay

    var body: some View {
        GeometryReader { geometry in
            if model.visible, let settings = model.settings, let run = model.run {
                CloudFishingPanel(run: run)
                    .frame(width: geometry.size.width * settings.w, height: geometry.size.height * settings.h, alignment: .top)
                    .offset(x: geometry.size.width * settings.x, y: geometry.size.height * settings.y)
                    .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.25), value: model.visible)
        .task { await model.poll() }
    }
}

private struct CloudFishingPanel: View {
    let run: CloudFishingOverlay.Run

    private static let text = Color(red: 0.97, green: 0.96, blue: 0.93)
    private static let dim = Color(red: 0.66, green: 0.69, blue: 0.62)
    private static let gold = Color(red: 0.91, green: 0.77, blue: 0.42)
    private static let sage = Color(red: 0.42, green: 0.50, blue: 0.36)
    private static let listening = Color(red: 0.85, green: 0.71, blue: 0.29)

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Circle()
                    .fill(run.paused ? Self.dim : Self.listening)
                    .frame(width: 10, height: 10)
                Text(run.paused ? "Paused · \(run.minutes) min" : "Fishing · \(run.minutes) min")
                Spacer(minLength: 8)
                if let place = run.place ?? run.zone {
                    Text(place).lineLimit(1)
                }
            }
            .font(.system(size: 16))
            .foregroundStyle(Self.dim)

            HStack(alignment: .center, spacing: 8) {
                if let perHour = run.goldPerHour {
                    CloudMoneyView(copper: perHour, size: 32, weight: .bold, color: Self.gold)
                } else {
                    Text("–").font(.system(size: 32, weight: .bold)).foregroundStyle(Self.gold)
                }
                Text("/ hour")
                    .font(.system(size: 16))
                    .foregroundStyle(Self.dim)
                Spacer(minLength: 8)
                Text("\(run.caught) caught ·")
                    .font(.system(size: 15))
                    .foregroundStyle(Self.text)
                CloudMoneyView(copper: run.gold, size: 15, weight: .semibold, color: Self.text)
            }

            Text("gold per \(run.barMinutes) min · last \(run.barMinutes * run.bars.count) min")
                .font(.system(size: 12))
                .foregroundStyle(Self.dim)
            bars

            ForEach(run.top) { item in
                HStack(spacing: 8) {
                    AsyncImage(url: item.iconURL) { image in
                        image.resizable()
                    } placeholder: {
                        Self.dim.opacity(0.3)
                    }
                    .frame(width: 22, height: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    Text(item.name).lineLimit(1).foregroundStyle(Self.color(of: item.quality))
                    Text("×\(item.count)").foregroundStyle(Self.dim)
                    Spacer(minLength: 8)
                    CloudMoneyView(copper: item.value, size: 16, weight: .semibold, color: Self.text)
                }
                .font(.system(size: 16))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(red: 0.086, green: 0.106, blue: 0.09).opacity(0.96))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Self.text.opacity(0.12), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.45), radius: 15, y: 10)
    }

    private var bars: some View {
        let highest = max(run.bars.max() ?? 0, 1)
        return HStack(alignment: .bottom, spacing: 3) {
            ForEach(run.bars.indices, id: \.self) { index in
                RoundedRectangle(cornerRadius: 2)
                    .fill(index == run.bars.count - 1 ? Self.gold : Self.sage)
                    .frame(height: max(3, 28 * run.bars[index] / highest))
            }
        }
        .frame(height: 30, alignment: .bottom)
    }

    /// WoW's item quality colours (common = plain text).
    private static func color(of quality: String?) -> Color {
        switch quality {
        case "poor": Color(red: 0.62, green: 0.62, blue: 0.62)
        case "uncommon": Color(red: 0.12, green: 1, blue: 0)
        case "rare": Color(red: 0, green: 0.44, blue: 0.87)
        case "epic": Color(red: 0.64, green: 0.21, blue: 0.93)
        default: text
        }
    }
}

/// Money the way WoW shows it: the two largest of gold, silver and copper, each amount followed
/// by its coin (drawn, so it's sharp at any size and needs no download).
struct CloudMoneyView: View {
    let copper: Double
    let size: CGFloat
    var weight: Font.Weight = .regular
    var color: Color = .white

    private enum Coin {
        case gold, silver, copper

        var colors: [Color] {
            switch self {
            case .gold: [Color(red: 1, green: 0.88, blue: 0.45), Color(red: 0.78, green: 0.56, blue: 0.1)]
            case .silver: [Color(red: 0.95, green: 0.95, blue: 0.97), Color(red: 0.58, green: 0.6, blue: 0.64)]
            case .copper: [Color(red: 0.93, green: 0.6, blue: 0.4), Color(red: 0.6, green: 0.3, blue: 0.16)]
            }
        }
    }

    private var parts: [(Int, Coin)] {
        let total = Int(copper.rounded())
        let gold = total / 10000, silver = total / 100 % 100, rest = total % 100
        if gold > 0 { return silver > 0 ? [(gold, .gold), (silver, .silver)] : [(gold, .gold)] }
        if silver > 0 { return rest > 0 ? [(silver, .silver), (rest, .copper)] : [(silver, .silver)] }
        return [(rest, .copper)]
    }

    var body: some View {
        HStack(spacing: size * 0.25) {
            ForEach(parts.indices, id: \.self) { index in
                let (amount, coin) = parts[index]
                HStack(spacing: size * 0.12) {
                    Text("\(amount)")
                        .font(.system(size: size, weight: weight))
                        .foregroundStyle(color)
                        .monospacedDigit()
                    Circle()
                        .fill(LinearGradient(colors: coin.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                        .overlay(Circle().strokeBorder(.black.opacity(0.35), lineWidth: max(1, size * 0.05)))
                        .frame(width: size * 0.6, height: size * 0.6)
                }
            }
        }
    }
}
