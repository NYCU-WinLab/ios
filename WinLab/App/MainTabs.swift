import SwiftUI

/// The app's four places, in the system tab bar: chat, today in the lab, the lab's cloud and the member's account.
/// The chat list loads here, so its unread count can sit on the tab and on the app icon from any tab.
struct MainTabs: View {
    enum Place: Hashable { case chat, today, cloud, me }

    @Environment(Portal.self) private var portal
    @State private var chats = ChannelsModel()
    @State private var place = Place.chat
    @Binding var open: String?

    var body: some View {
        TabView(selection: $place) {
            Tab("聊天", systemImage: "bubble.left.and.bubble.right", value: .chat) {
                ChannelsScreen(model: chats, open: $open)
            }
            .badge(chats.unread)
            Tab("今天", systemImage: "sun.max", value: .today) {
                TodayScreen()
            }
            Tab("雲端", systemImage: "folder", value: .cloud) {
                CloudScreen()
            }
            Tab("我", systemImage: "person.crop.circle", value: .me) {
                MeScreen()
            }
        }
        // WinLab's colour where the system would use blue: the chosen tab, plain buttons, links.
        .tint(Color("Brand"))
        .task { await chats.load(portal) }
        .task {
            for await change in portal.changes() {
                portal.lastChange = (portal.lastChange.number + 1, change)
                if change.hasPrefix("chat:") || change == "reconnected" { await chats.load(portal) }
            }
        }
        // A notification or a call opens a conversation: that is in the chat tab.
        .onChange(of: open) { _, id in if id != nil { place = .chat } }
    }
}
