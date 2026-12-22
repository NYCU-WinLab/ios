import Foundation
import WidgetKit

/// What the widgets show: the unread count, today's bento and the next lab meeting. Built by the widget extension
/// (LabReader) and kept there as the last good answer.
nonisolated struct Lab: Codable, Equatable, Sendable {
    struct Bento: Codable, Equatable, Sendable {
        let restaurant: String?
        let open: Bool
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

    /// The same answer on another day: that day's bento is not known to exist, and a past meeting is no longer next.
    func on(_ day: String) -> Lab {
        guard day != self.day else { return self }
        return Lab(day: day, unread: unread, bento: nil, meeting: meeting.flatMap { $0.date >= day ? $0 : nil })
    }

    /// For the widget gallery: made up.
    static let sample = Lab(
        day: "2026-12-28", unread: 3, bento: Bento(restaurant: "好味便當", open: false, mine: ["雞腿飯"]),
        meeting: Meeting(date: "2026-12-28", start: "15:30", presenter: "王小明"))

    static let kind = "tw.winlab.app.lab"

    /// Asks iOS to read the widgets again; costs nothing from their daily budget while the app is in front.
    static func reload() { WidgetCenter.shared.reloadTimelines(ofKind: kind) }
}

nonisolated extension Lab {
    var unreadWords: String { unread == 0 ? "沒有未讀" : "\(unread) 則未讀" }

    var bentoWords: String {
        guard let bento else { return "今天沒有便當" }
        if !bento.mine.isEmpty { return bento.mine.joined(separator: "、") }
        return bento.open ? "點餐中" : "沒有點餐"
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
