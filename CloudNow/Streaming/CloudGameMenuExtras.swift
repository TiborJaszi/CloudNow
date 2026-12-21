import Foundation
import Observation
import os
import SwiftUI

private nonisolated let menuExtrasLog = Logger(subsystem: "com.owenselles.CloudNow2", category: "GameMenuExtras")

/// Extra in-game menu buttons served by the home server that Share Video sends to
/// (`http://<that host>/game/menu?game=<title>`). For World of Warcraft that is start, pause and
/// stop fishing on this Apple TV, the fishing overlay (`CloudFishingOverlay`) on/off and, on the
/// bedroom TV, the WoW lights (on/off, colours from the zone or the screen). The server knows the TV by its address and decides what applies; when it can't be
/// reached the menu shows nothing extra.
@MainActor
@Observable
final class CloudGameMenuExtras {
    struct Fishing: Decodable, Equatable {
        let on: Bool
        let here: Bool
        let paused: Bool
    }

    struct WowLights: Decodable, Equatable {
        let on: Bool
        let mode: String

        var followsScreen: Bool { mode == "Screen" }
    }

    struct Overlay: Decodable, Equatable {
        let on: Bool
    }

    struct Menu: Decodable, Equatable {
        var fishing: Fishing?
        var wowLights: WowLights?
        var overlay: Overlay?
        var error: String?
    }

    private struct Change: Encodable {
        var fishing: Bool?
        var fishingPaused: Bool?
        var wowLights: Bool?
        var lightMode: String?
        var overlay: Bool?
    }

    private(set) var menu = Menu()
    /// The change being sent, shown on its button until the server answers (a fishing start
    /// waits for this TV's game sound, up to a few seconds).
    private(set) var pending: String?

    @ObservationIgnored private let game: String
    @ObservationIgnored private let session = URLSession(configuration: .ephemeral)

    init(game: String) {
        self.game = game
    }

    func refresh() async {
        guard pending == nil else { return }
        await send(nil)
    }

    func setFishing(_ on: Bool) async {
        await change(Change(fishing: on), pending: on ? "Starting fishing…" : "Stopping fishing…")
    }

    func setFishingPaused(_ paused: Bool) async {
        await change(Change(fishingPaused: paused), pending: paused ? "Pausing fishing…" : "Resuming fishing…")
    }

    func setOverlay(_ on: Bool) async {
        await change(Change(overlay: on), pending: on ? "Showing the fishing overlay…" : "Hiding the fishing overlay…")
    }

    func setWowLights(_ on: Bool) async {
        await change(Change(wowLights: on), pending: on ? "Turning WoW lights on…" : "Turning WoW lights off…")
    }

    func switchLightMode() async {
        let next = menu.wowLights?.followsScreen == true ? "Zone" : "Screen"
        await change(Change(lightMode: next), pending: "Switching to \(next)…")
    }

    private func change(_ change: Change, pending label: String) async {
        guard pending == nil else { return }
        pending = label
        defer { pending = nil }
        await send(change)
    }

    private func send(_ change: Change?) async {
        guard let url = endpoint else { return }
        var request = URLRequest(url: url, timeoutInterval: change == nil ? 4 : 15)
        if let change {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONEncoder().encode(change)
        }
        do {
            let (data, _) = try await session.data(for: request)
            menu = try JSONDecoder().decode(Menu.self, from: data)
        } catch {
            menuExtrasLog.debug("Game menu not loaded: \(error.localizedDescription, privacy: .public)")
            if change != nil {
                menu.error = "Couldn't reach the home server"
            }
        }
    }

    private var endpoint: URL? {
        let address = UserDefaults.standard.string(forKey: CloudVideoShare.addressDefaultsKey) ?? CloudVideoShare.defaultAddress
        guard var components = URLComponents(string: address.trimmingCharacters(in: .whitespaces)) else { return nil }
        components.scheme = components.scheme == "wss" ? "https" : "http"
        components.path = "/game/menu"
        components.queryItems = [URLQueryItem(name: "game", value: game)]
        return components.url
    }
}

/// The extra buttons in the pause menu, between the controller mode and Statistics.
struct CloudGameMenuExtrasActions: View {
    let extras: CloudGameMenuExtras

    var body: some View {
        if let fishing = extras.menu.fishing {
            if fishing.on {
                menuButton(
                    fishing.paused ? "Resume fishing" : "Pause fishing",
                    systemImage: fishing.paused ? "play.fill" : "pause.fill",
                    tint: fishing.paused ? .yellow : nil
                ) {
                    await extras.setFishingPaused(!fishing.paused)
                }
            }
            menuButton(
                fishing.on ? "Stop fishing" : "Start fishing",
                systemImage: fishing.on ? "stop.fill" : "fish",
                tint: fishing.on ? .orange : nil
            ) {
                await extras.setFishing(!fishing.on)
            }
        }

        if let overlay = extras.menu.overlay {
            menuButton(
                overlay.on ? "Fishing overlay: On" : "Fishing overlay: Off",
                systemImage: overlay.on ? "rectangle.inset.bottomleft.filled" : "rectangle.inset.bottomleft"
            ) {
                await extras.setOverlay(!overlay.on)
            }
        }

        if let lights = extras.menu.wowLights {
            menuButton(
                lights.on ? "WoW lights: On" : "WoW lights: Off",
                systemImage: lights.on ? "lightbulb.fill" : "lightbulb",
                tint: lights.on ? .yellow : nil
            ) {
                await extras.setWowLights(!lights.on)
            }

            menuButton(
                lights.followsScreen ? "Lights follow: Screen" : "Lights follow: Zone",
                systemImage: lights.followsScreen ? "tv" : "map"
            ) {
                await extras.switchLightMode()
            }
        }

        if let pending = extras.pending {
            Label(pending, systemImage: "hourglass")
                .font(.caption)
        } else if let error = extras.menu.error {
            Label(error, systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }

    /// Never disabled while a change is sent: tvOS would move the focus away. A second press
    /// is ignored by the model instead.
    private func menuButton(
        _ title: String,
        systemImage: String,
        tint: Color? = nil,
        action: @escaping @MainActor () async -> Void
    ) -> some View {
        Button {
            Task { await action() }
        } label: {
            Label(title, systemImage: systemImage)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.bordered)
        .tint(tint)
    }
}
