import SwiftUI
import WidgetKit

/// The unread count, today's bento and the next lab meeting on the Home Screen; the count or the meeting's time on the
/// Lock Screen.
struct LabWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Lab.kind, provider: LabProvider()) { LabEntryView(entry: $0) }
            .configurationDisplayName("實驗室")
            .description("未讀訊息、今天的便當和下一次會議。")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
            .pushHandler(LabPushHandler.self)
    }
}

/// The portal pushes when something the widget shows has changed; iOS then asks LabProvider for a new timeline.
nonisolated struct LabPushHandler: WidgetPushHandler {
    func pushTokenDidChange(_ pushInfo: WidgetPushInfo, widgets: [WidgetInfo]) {
        let token = widgets.isEmpty ? nil : pushInfo.token
        Task { @MainActor in
            let portal = Portal(auth: Auth())
            if portal.auth.signedIn { await Lab.register(token, portal: portal) }
        }
    }
}

private struct LabEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: LabEntry

    var body: some View {
        LabView(state: entry.state, family: family)
            .containerBackground(.background, for: .widget)
            .widgetURL(LabView.url(family))
    }
}

nonisolated struct LabEntry: TimelineEntry {
    let date: Date
    let state: LabState
}

/// Reads the portal every half hour, on the portal's push, and whenever the app asks (Lab.reload). The bento's closing
/// time passes, and the day turns at midnight in Taipei, without a read.
nonisolated struct LabProvider: TimelineProvider {
    func placeholder(in context: Context) -> LabEntry { LabEntry(date: .now, state: .ready(.sample)) }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (LabEntry) -> Void) {
        if context.isPreview { return completion(placeholder(in: context)) }
        Task { @MainActor in completion(LabEntry(date: .now, state: await LabReader.read())) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<LabEntry>) -> Void) {
        Task { @MainActor in
            let state = await LabReader.read()
            var entries = [LabEntry(date: .now, state: state)]
            if case .ready(let lab) = state {
                let midnight = Taipei.midnight(after: .now)
                let closes = lab.bento?.closesAt.flatMap { $0 < midnight ? $0 : nil }
                for date in [closes, midnight].compactMap({ $0 }) {
                    entries.append(LabEntry(date: date, state: .ready(lab.at(date))))
                }
            }
            completion(Timeline(entries: entries, policy: .after(.now.addingTimeInterval(30 * 60))))
        }
    }
}

/// Reads the three parts as the signed-in member. A part the portal does not answer keeps its last good value, held in
/// the extension's own storage until the member signs out.
enum LabReader {
    private static let store = "lab"

    static func read() async -> LabState {
        let portal = Portal(auth: Auth())
        guard portal.auth.signedIn else { return ended() }
        let today = Taipei.today
        let last = UserDefaults.standard.data(forKey: store)
            .flatMap { try? JSONDecoder().decode(Lab.self, from: $0) }?.at(.now)

        async let unread = answer { try await portal.run("get_unread", as: Unread.self).count }
        async let bento = answer { try await Self.bento(portal, today) }
        async let meeting = answer { try await Self.meeting(portal) }
        let (count, order, next) = await (unread, bento, meeting)
        guard portal.auth.signedIn else { return ended() }

        guard let count = count ?? last?.unread else { return .failed }
        guard order != nil || last != nil, next != nil || last != nil else { return .failed }
        let lab = Lab(day: today, unread: count, bento: order ?? last?.bento, meeting: next ?? last?.meeting).at(.now)
        UserDefaults.standard.set(try? JSONEncoder().encode(lab), forKey: store)
        return .ready(lab)
    }

    private static func ended() -> LabState {
        UserDefaults.standard.removeObject(forKey: store)
        return .signedOut
    }

    /// nil when the portal did not answer; the answer itself may be that there is nothing.
    private static func answer<Value: Sendable>(_ read: () async throws -> Value) async -> Value? {
        try? await read()
    }

    private static func bento(_ portal: Portal, _ today: String) async throws -> Lab.Bento? {
        let orders = try await portal.run("list_bento_orders", ["limit": 5], as: BentoOrderList.self).orders
            .filter { $0.date == today }
        guard let pick = orders.first(where: { $0.status == "open" }) ?? orders.first else { return nil }
        let me = try await portal.run("whoami", as: Me.self)
        let order = try await portal.run("get_bento_order", ["orderId": pick.id], as: BentoOrder.self)
        return Lab.Bento(restaurant: order.restaurant.name, open: order.open, closesAt: order.order.closesAt,
                         mine: order.lines.filter { $0.userId == me.id }.map(\.name))
    }

    private static func meeting(_ portal: Portal) async throws -> Lab.Meeting? {
        guard let next = try await portal.run("get_next_lab_meeting", as: NextMeeting.self).meeting else { return nil }
        return Lab.Meeting(date: next.date, start: String(next.startsAt.prefix(5)), presenter: next.presenter?.name)
    }
}

nonisolated private struct Unread: Decodable { let count: Int }

nonisolated private struct NextMeeting: Decodable {
    struct Meeting: Decodable {
        struct Presenter: Decodable { let name: String }
        let date: String
        let startsAt: String
        let presenter: Presenter?
    }
    let meeting: Meeting?
}
