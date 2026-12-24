import SwiftUI

/// Places room points on screen: the ceiling floats above the floor, both seen from behind the sofa.
struct RoomProjection {
    let size: CGSize

    func point(_ p: RoomPoint) -> CGPoint {
        let depth = (1 - p.y) / 2 // 0 at the TV, 1 at the back wall
        let half = size.width * (0.31 + 0.13 * depth)
        let ceiling = size.height * (0.10 + 0.24 * depth)
        let floor = size.height * (0.57 + 0.33 * depth)
        return CGPoint(x: size.width / 2 + p.x * half, y: floor + (ceiling - floor) * p.z)
    }

    func plane(z: Double) -> Path {
        let corners = [(-1.0, 1.0), (1, 1), (1, -1), (-1, -1)].map { point(RoomPoint(x: $0.0 * 1.12, y: $0.1 * 1.12, z: z)) }
        return Path { path in
            path.addLines(corners)
            path.closeSubpath()
        }
    }
}

/// The room itself: floor, ceiling, TV and sofa, with an optional moving sound.
struct RoomBackdrop: View {
    var sound: RoomPoint?

    var body: some View {
        Canvas { context, size in
            let room = RoomProjection(size: size)
            context.fill(room.plane(z: 0), with: .color(.white.opacity(0.05)))
            context.stroke(room.plane(z: 0), with: .color(.white.opacity(0.22)), lineWidth: 2)
            context.fill(room.plane(z: 1), with: .color(Theme.sage.opacity(0.07)))
            context.stroke(room.plane(z: 1), with: .color(Theme.sage.opacity(0.4)), lineWidth: 2)
            for (x, y) in [(-1.12, 1.12), (1.12, 1.12), (1.12, -1.12), (-1.12, -1.12)] {
                line(from: RoomPoint(x: x, y: y, z: 0), to: RoomPoint(x: x, y: y, z: 1), room, context, .white.opacity(0.1))
            }

            let left = room.point(RoomPoint(x: -0.5, y: 1.12, z: 0.13)), right = room.point(RoomPoint(x: 0.5, y: 1.12, z: 0.42))
            let tv = CGRect(x: left.x, y: right.y, width: right.x - left.x, height: left.y - right.y)
            context.fill(Path(roundedRect: tv, cornerRadius: 8), with: .color(.black.opacity(0.6)))
            context.stroke(Path(roundedRect: tv, cornerRadius: 8), with: .color(.white.opacity(0.35)), lineWidth: 2)

            let seat = room.point(RoomPoint(x: 0, y: -0.25, z: 0))
            context.draw(Text(Image(systemName: "sofa.fill")).font(.system(size: 64)).foregroundColor(.white.opacity(0.35)), at: seat)

            if let sound {
                line(from: RoomPoint(x: sound.x, y: sound.y, z: 0), to: sound, room, context, Theme.terracotta.opacity(0.8))
                let shadow = room.point(RoomPoint(x: sound.x, y: sound.y, z: 0)), at = room.point(sound)
                context.fill(Path(ellipseIn: CGRect(x: shadow.x - 22, y: shadow.y - 8, width: 44, height: 16)), with: .color(.black.opacity(0.5)))
                context.fill(Path(ellipseIn: CGRect(x: at.x - 44, y: at.y - 44, width: 88, height: 88)), with: .color(Theme.terracotta.opacity(0.25)))
                context.fill(Path(ellipseIn: CGRect(x: at.x - 22, y: at.y - 22, width: 44, height: 44)), with: .color(Theme.terracotta))
            }
        }
        .accessibilityHidden(true)
    }

    private func line(from a: RoomPoint, to b: RoomPoint, _ room: RoomProjection, _ context: GraphicsContext, _ color: Color) {
        let path = Path { $0.move(to: room.point(a)); $0.addLine(to: room.point(b)) }
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2, dash: [6, 8]))
    }
}

/// The room with its twelve speakers. With an action they can be selected with the remote.
struct SpeakerMap: View {
    var active: Speaker?
    var select: ((Speaker) -> Void)?

    var body: some View {
        GeometryReader { geometry in
            let room = RoomProjection(size: geometry.size)
            RoomBackdrop()
            ForEach(Speaker.allCases) { speaker in
                node(speaker).position(room.point(speaker.place))
            }
        }
    }

    @ViewBuilder private func node(_ speaker: Speaker) -> some View {
        if let select {
            Button { select(speaker) } label: { SpeakerDot(speaker: speaker, active: speaker == active) }
                .buttonStyle(DotButton())
                .accessibilityLabel(speaker.name)
        } else {
            SpeakerDot(speaker: speaker, active: speaker == active)
        }
    }

    private struct DotButton: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { configuration.label }
    }
}

private struct SpeakerDot: View {
    let speaker: Speaker
    let active: Bool
    @Environment(\.isFocused) private var focused

    var body: some View {
        Text(speaker.short)
            .font(.system(size: 24, weight: .bold, design: .rounded))
            .foregroundStyle(active || focused ? Theme.ink : .white)
            .frame(width: 82, height: 82)
            .background(active ? Theme.terracotta : focused ? Theme.sand : Color(white: 0.24), in: Circle())
            .overlay(Circle().strokeBorder(speaker.isCeiling ? Theme.sage : .white.opacity(0.35), lineWidth: 3))
            .overlay {
                if active {
                    Circle().stroke(Theme.terracotta, lineWidth: 4).phaseAnimator([false, true]) { ring, grown in
                        ring.scaleEffect(grown ? 1.7 : 1).opacity(grown ? 0 : 0.9)
                    } animation: { $0 ? .easeOut(duration: 0.8) : nil }
                }
            }
            .scaleEffect(focused ? 1.18 : 1)
            .animation(.easeOut(duration: 0.15), value: focused)
    }
}
