import Foundation
import WidgetKit

/// What the widgets show: the unread count, today's bento and the next lab meeting. Built by the widget extension
/// (LabReader) and kept there as the last good answer.
nonisolated struct Lab: Codable, Equatable, Sendable {
    struct Bento: Codable, Equatable, Sendable {
        let restaurant: String?
        let open: Bool
        /// When the admin means to send the order: only shown, an order past it still takes dishes.
        var closesAt: Date?
        /// The dishes the member ordered.
        let mine: [String]
    }

    struct Meeting: Codable, Equatable, Sendable {
        /// 2026-12-28, in Taipei.
        let date: String
        /// 15:30
        let start: String
        let presenter: String?
    }

    /// The day the bento is for.
    var day: String
    var unread: Int
    var bento: Bento?
    var meeting: Meeting?

    /// The same answer at a later time: a closing time that has passed is not shown. On another day that day's bento is
    /// not known to exist, and a past meeting is no longer next.
    func at(_ date: Date) -> Lab {
        var lab = self
        if let closes = bento?.closesAt, closes <= date { lab.bento?.closesAt = nil }
        let day = Taipei.day(date)
        guard day != self.day else { return lab }
        return Lab(day: day, unread: unread, bento: nil, meeting: meeting.flatMap { $0.date >= day ? $0 : nil })
    }

    /// For the widget gallery: made up.
    static let sample = Lab(
        day: "2026-12-28", unread: 3, bento: Bento(restaurant: "好味便當", open: false, mine: ["雞腿飯"]),
        meeting: Meeting(date: "2026-12-28", start: "15:30", presenter: "王小明"))

    static let kind = "tw.winlab.app.lab"

    /// Asks iOS to read the widgets again; costs nothing from their daily budget while the app is in front.
    static func reload() { WidgetCenter.shared.reloadTimelines(ofKind: kind) }

    /// The widgets' push token; nil when no widget takes pushes. Off the main actor: WidgetCenter is not Sendable.
    @concurrent static func pushToken() async -> Data? { await WidgetCenter.shared.currentPushInfo?.token }

    /// Gives the portal this phone's widget push token (portal#827), or takes it back with nil. The portal refuses one
    /// before the phone itself is registered (add_app_device), so the app sends it again after that.
    @MainActor static func register(_ token: Data?, portal: Portal) async {
        let hex: Any = token.map { $0.map { String(format: "%02x", $0) }.joined() } ?? NSNull()
        try? await portal.send("set_widget_token", ["token": hex])
    }
}

nonisolated extension Lab {
    var unreadWords: String { unread == 0 ? "沒有未讀" : "\(unread) 則未讀" }

    var bentoWords: String {
        guard let bento else { return "今天沒有便當" }
        if !bento.mine.isEmpty { return bento.mine.joined(separator: "、") }
        guard bento.open else { return "沒有點餐" }
        guard let closes = bento.closesAt else { return "點餐中" }
        let day = Taipei.day(closes)
        return "點餐到 \(day == self.day ? "" : Taipei.short(day) + " ")\(Taipei.time(closes))"
    }

    /// 今天 15:30, or 12/28 週一 15:30.
    var meetingWords: String {
        guard let meeting else { return "沒有會議" }
        return "\(meeting.date == day ? "今天" : Taipei.short(meeting.date)) \(meeting.start)"
    }
}

/// The lab's days, as the portal names them.
nonisolated enum Taipei {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Taipei")!
        return calendar
    }()

    static var today: String { day(.now) }

    static func day(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    static func time(_ date: Date) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour!, parts.minute!)
    }

    static func midnight(after date: Date) -> Date {
        calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date))!
    }

    /// 12/28 週一 from 2026-12-28.
    static func short(_ day: String) -> String {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return day }
        let weekday = Array("日一二三四五六")[calendar.component(.weekday, from: date) - 1]
        return "\(parts[1])/\(parts[2]) 週\(weekday)"
    }
}
