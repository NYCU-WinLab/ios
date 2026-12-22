import SwiftUI
import UIKit
import WinLabUI

/// Me: who is signed in (whoami), their notifications in Settings, signing out and the app's version.
struct MeScreen: View {
    @Environment(Portal.self) private var portal
    @Environment(Push.self) private var push
    @State private var signingOut = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: Space.medium) {
                        PersonAvatar(person: person, size: Metrics.profileAvatar)
                        VStack(alignment: .leading, spacing: Space.hairline) {
                            Text(portal.me?.name ?? " ").font(.title3.weight(.semibold))
                            if let username = portal.me?.username {
                                Text(username).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, Space.tight)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("profile")
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                    if let email = portal.me?.email {
                        LabeledContent("信箱", value: email)
                    }
                }
                Section {
                    Button {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        Label("通知", systemImage: "bell")
                    }
                    .foregroundStyle(.primary)
                }
                Section {
                    Button("登出", role: .destructive) {
                        signingOut = true
                        Task { await push.signOut() }
                    }
                    .disabled(signingOut)
                } footer: {
                    Text("版本 \(Self.version)")
                }
            }
            .belowLargeTitle()
            .navigationTitle("我")
        }
        // Each time the tab shows, so a picture changed on the website is here too.
        .task {
            await portal.loadMe()
            await portal.loadMembers()
        }
    }

    /// The member with their picture; until the members are read, their first letter (whoami has no picture).
    private var person: Person? {
        guard let me = portal.me else { return nil }
        return portal.members.first { $0.id == me.id }?.person
            ?? Person(id: me.id, kind: "member", display_name: me.name, note: nil, avatar: nil)
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short)（\(build)）"
    }
}
