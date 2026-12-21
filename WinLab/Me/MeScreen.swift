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
        .task { await portal.loadMe() }
    }

    /// The round mark with the member's first letter, as the chat shows someone without a picture.
    private var person: Person? {
        portal.me.map { Person(id: $0.id, kind: "member", display_name: $0.name, note: nil, avatar: nil) }
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short)（\(build)）"
    }
}
