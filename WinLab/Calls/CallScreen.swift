import LiveKit
import SwiftUI
import WinLabUI

/// The call the member is in, full screen: the other people's video (or their names), the member's own camera in a
/// corner, and the three controls.
struct CallScreen: View {
    @Environment(Calls.self) private var calls
    @Environment(Portal.self) private var portal
    let live: Calls.Live

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            people
            VStack {
                VStack(spacing: Space.tight) {
                    Text(live.title).font(.title2.weight(.semibold))
                    status.font(.callout.monospacedDigit()).foregroundStyle(.white.opacity(0.7))
                }
                .foregroundStyle(.white)
                .padding(.top, Space.section)
                Spacer()
                HStack(spacing: Space.wide) {
                    control(live.muted ? "mic.slash.fill" : "mic.fill", live.muted ? "取消靜音" : "靜音", on: live.muted) {
                        Task { await calls.toggleMute() }
                    }
                    control(live.camera ? "video.fill" : "video.slash.fill", live.camera ? "關鏡頭" : "開鏡頭",
                            on: live.camera) {
                        Task { await calls.toggleCamera() }
                    }
                    Button {
                        Task { await calls.hangUp() }
                    } label: {
                        Image(systemName: "phone.down.fill").font(.title2).frame(width: Metrics.callButton, height: Metrics.callButton)
                    }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.circle)
                    .tint(.red)
                    .accessibilityLabel("掛斷")
                }
                .padding(.bottom, Space.section)
            }
        }
        .overlay(alignment: .topTrailing) {
            if live.camera, let track = calls.room?.localParticipant.firstCameraVideoTrack {
                SwiftUIVideoView(track, layoutMode: .fill, mirrorMode: .mirror)
                    .frame(width: Metrics.selfViewWidth, height: Metrics.selfViewHeight)
                    .clipShape(.rect(cornerRadius: Corner.inner))
                    .padding(Space.edge)
            }
        }
    }

    @ViewBuilder
    private var people: some View {
        let _ = calls.tick
        let remote = calls.room?.remoteParticipants.values.map { $0 } ?? []
        if let video = remote.compactMap(\.firstCameraVideoTrack).first {
            SwiftUIVideoView(video, layoutMode: .fill).ignoresSafeArea()
        } else {
            // One person large in the middle; several as rows.
            let alone = remote.count == 1
            VStack(alignment: alone ? .center : .leading, spacing: Space.medium) {
                ForEach(remote, id: \.sid) { participant in
                    let person = person(participant)
                    let row = alone ? AnyLayout(VStackLayout(spacing: Space.medium))
                        : AnyLayout(HStackLayout(spacing: Space.medium))
                    row {
                        PersonAvatar(person: person, size: alone ? Metrics.callAvatar : Control.field)
                        Text(person.display_name).font(.title3)
                    }
                }
            }
            // The screen is black in light mode too.
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
            .task { if portal.members.isEmpty { await portal.loadMembers() } }
        }
    }

    /// Who a participant is: the portal names them "<member id>.<device>" in the room.
    private func person(_ participant: RemoteParticipant) -> Person {
        let id = participant.identity?.stringValue.split(separator: ".").first.map(String.init)
        return portal.members.first { $0.id == id }?.person
            ?? Person(id: nil, kind: nil, display_name: participant.name ?? "", note: nil, avatar: nil)
    }

    private var status: some View {
        Group {
            if let since = live.since {
                let _ = calls.tick
                if (calls.room?.remoteParticipants.isEmpty ?? true) && live.isDM {
                    Text("響鈴中")
                } else {
                    Text(since, style: .timer)
                }
            } else {
                Text("連線中")
            }
        }
    }

    private func control(_ symbol: String, _ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title2).frame(width: Metrics.callButton, height: Metrics.callButton)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .tint(on ? .white : nil)
        .accessibilityLabel(label)
    }
}

/// A ringing call on the app's own screen: the simulator's stand-in for CallKit.
struct RingingScreen: View {
    @Environment(Calls.self) private var calls
    let ringing: Calls.Ringing

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: Space.medium) {
                Text(ringing.from).font(.largeTitle.weight(.semibold))
                Text("WinLab 通話").foregroundStyle(.white.opacity(0.7))
                Spacer()
                HStack(spacing: Metrics.answerGap) {
                    ringButton("phone.down.fill", "拒接", tint: .red) { Task { await calls.decline() } }
                    ringButton("phone.fill", "接聽", tint: .green) { Task { await calls.answer() } }
                }
                .padding(.bottom, Space.wide)
            }
            .foregroundStyle(.white)
            .padding(.top, 96)
        }
    }

    private func ringButton(_ symbol: String, _ label: String, tint: Color, action: @escaping () -> Void) -> some View {
        VStack(spacing: Space.small) {
            Button(action: action) {
                Image(systemName: symbol).font(.title).frame(width: Metrics.answerButton, height: Metrics.answerButton)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.circle)
            .tint(tint)
            .accessibilityLabel(label)
            Text(label).font(.callout)
        }
    }
}
