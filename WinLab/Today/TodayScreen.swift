import SwiftUI
import WinLabUI

/// What Today reads: today's lunch order, today's meetings, whether the door answers, and who the member is.
@Observable
final class TodayModel {
    private(set) var order: BentoOrder?
    private(set) var meetings: [MeetingList.Booking] = []
    private(set) var lab: NextLabMeeting.Meeting?
    /// What each project group is called, by its name.
    private(set) var groups: [String: String] = [:]
    private(set) var door: DoorStatus?
    private(set) var failed: String?
    private(set) var loaded = false

    func load(_ portal: Portal) async {
        await portal.loadMe()
        let today = Self.today
        async let orders = portal.run("list_bento_orders", ["limit": 5], as: BentoOrderList.self)
        async let booked = portal.run("list_meetings", ["date": today, "days": 1], as: MeetingList.self)
        async let groups = portal.run("list_project_groups", as: ProjectGroupList.self)
        async let members: Void = portal.loadMembers()
        async let door = portal.run("get_door_status", as: DoorStatus.self)
        do {
            let todays = try await orders.orders.filter { $0.date == today }
            if let pick = todays.first(where: { $0.status == "open" }) ?? todays.first {
                order = try await portal.run("get_bento_order", ["orderId": pick.id], as: BentoOrder.self)
            } else {
                order = nil
            }
            let kept = try await booked.bookings.filter { $0.status != "cancelled" }
            if kept.contains(where: { $0.labMeetingId != nil }) {
                let next = try? await portal.run("get_next_lab_meeting", as: NextLabMeeting.self)
                lab = next?.meeting.flatMap { $0.date == today ? $0 : nil }
            }
            meetings = kept
            self.door = try? await door
            failed = nil
        } catch { failed = error.localizedDescription }
        loaded = true
        // Names and pictures come on top: without them a meeting still shows, with its own words and first letters.
        await members
        if let read = try? await groups {
            self.groups = Dictionary(read.groups.map { ($0.name, $0.label) }, uniquingKeysWith: { first, _ in first })
        }
    }

    /// Who is in a meeting, in the portal's order with the member first. An attendee is a member by email, as on the
    /// website; anyone else is a guest with their first letter. The lab meeting has its presenter and questioners.
    func people(_ meeting: MeetingList.Booking, _ portal: Portal) -> [Person] {
        let everyone: [Person]
        if meeting.labMeetingId != nil {
            let listed = [lab?.presenter].compactMap { $0 } + (lab?.questioners ?? [])
            everyone = listed.map { person($0.id, $0.name, portal) }
        } else {
            everyone = meeting.attendees.map { attendee in
                portal.members.first { $0.email?.lowercased() == attendee.email.lowercased() }?.person
                    ?? Person(id: nil, kind: nil, display_name: attendee.name, note: nil, avatar: nil)
            }
        }
        guard let me = portal.me?.id else { return everyone }
        return everyone.filter { $0.id == me } + everyone.filter { $0.id != me }
    }

    /// Who ordered, in the portal's order.
    func eaters(_ order: BentoOrder, _ portal: Portal) -> [Person] {
        order.people.map { person($0.userId, $0.name, portal) }
    }

    private func person(_ id: String, _ name: String, _ portal: Portal) -> Person {
        portal.members.first { $0.id == id }?.person
            ?? Person(id: id, kind: "member", display_name: name, note: nil, avatar: nil)
    }

    func presents(_ person: Person, _ meeting: MeetingList.Booking) -> Bool {
        meeting.labMeetingId != nil && person.id != nil && person.id == lab?.presenter?.id
    }

    /// A meeting's title. One left at the default "Meeting" goes by whose it is, as on the website.
    func title(_ meeting: MeetingList.Booking, _ portal: Portal) -> String {
        guard Self.untitled(meeting), let owner = meeting.meetingPrefix else { return meeting.title }
        return group(meeting) ?? groups[owner] ?? portal.members.first { $0.username == owner }?.name ?? owner
    }

    /// Its room and its project group, which is left out where the title already says it.
    func place(_ meeting: MeetingList.Booking, _ portal: Portal) -> String {
        let room = meeting.room ?? (meeting.labMeetingId == nil ? nil : lab?.location) ?? "線上"
        guard let group = group(meeting), group != title(meeting, portal) else { return room }
        return "\(room)，\(group)"
    }

    /// The project group's name; the lab meeting is everyone's.
    private func group(_ meeting: MeetingList.Booking) -> String? {
        meeting.labMeetingId == nil ? meeting.groupName.map { groups[$0] ?? $0 } : nil
    }

    private static func untitled(_ meeting: MeetingList.Booking) -> Bool { meeting.title.lowercased() == "meeting" }

    /// The member booked it, or is in it: the lab meeting counts for everyone.
    func mine(_ meeting: MeetingList.Booking, _ portal: Portal) -> Bool {
        guard let me = portal.me else { return false }
        return meeting.labMeetingId != nil || meeting.requestedBy == me.id
            || people(meeting, portal).contains { $0.id == me.id }
    }

    /// The member's own lines on today's order.
    func mine(_ me: Me?) -> [BentoOrder.Line] {
        guard let me, let order else { return [] }
        return order.lines.filter { $0.userId == me.id }
    }

    /// Today in Taipei, as the portal names days.
    static var today: String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Taipei")!
        let parts = calendar.dateComponents([.year, .month, .day], from: .now)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }
}

/// Today: open the door, today's bento (order, or see what I ordered) and today's meetings. One screen, no sub-menus.
struct TodayScreen: View {
    @Environment(Portal.self) private var portal
    @State private var model = TodayModel()
    @State private var ordering = false
    @State private var shown: MeetingList.Booking?
    @State private var failed: String?

    var body: some View {
        NavigationStack {
            List {
                if model.door?.configured == true {
                    Section {
                        DoorButton(online: model.door?.online != false)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }
                bento
                meetings
            }
            .belowLargeTitle()
            .navigationTitle("今天")
            .refreshable { await model.load(portal) }
            .overlay {
                if model.loaded, let failed = model.failed, model.order == nil, model.meetings.isEmpty {
                    ContentUnavailableView(failed, systemImage: "wifi.exclamationmark")
                }
            }
            .sheet(isPresented: $ordering) {
                if let order = model.order {
                    OrderSheet(order: order) { await model.load(portal) }
                }
            }
            .sheet(item: $shown) { MeetingSheet(meeting: $0, model: model) }
            .alert(failed ?? "", isPresented: Binding(get: { failed != nil }, set: { _ in failed = nil })) {
                Button("好") {}
            }
        }
        .task { await model.load(portal) }
        // The portal names each write by its action (add_bento_order_item, book_meeting).
        .onChange(of: portal.lastChange.number) {
            let change = portal.lastChange.name
            if change.contains("bento") || change.contains("meeting") || change == "reconnected" {
                Task { await model.load(portal) }
            }
        }
    }

    // MARK: Bento

    @ViewBuilder private var bento: some View {
        Section("便當") {
            if let order = model.order {
                let mine = model.mine(portal.me)
                HStack {
                    VStack(alignment: .leading, spacing: Space.hairline) {
                        Text(order.restaurant.name ?? "便當").font(.headline)
                        Text(order.open ? "點餐中" : "已送單").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    AvatarStack(people: model.eaters(order, portal))
                }
                ForEach(mine) { line in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: Space.hairline) {
                            Text(line.name)
                            if !line.options.isEmpty {
                                Text(line.options.map(\.label).joined(separator: "、"))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Text(price(line.price)).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                if order.open {
                    Button(mine.isEmpty ? "點餐" : "再點一份", systemImage: "plus") { ordering = true }
                        .accessibilityIdentifier("order")
                } else if mine.isEmpty {
                    Text("你今天沒有點").foregroundStyle(.secondary)
                }
            } else if model.loaded {
                Text("今天沒有訂單").foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Meetings

    @ViewBuilder private var meetings: some View {
        Section("會議") {
            if model.meetings.isEmpty, model.loaded {
                Text("今天沒有會議").foregroundStyle(.secondary)
            }
            ForEach(model.meetings) { meeting in
                Button { shown = meeting } label: { row(meeting) }
                    .foregroundStyle(.primary)
                    .accessibilityIdentifier("meeting")
            }
        }
    }

    private func row(_ meeting: MeetingList.Booking) -> some View {
        let mine = model.mine(meeting, portal)
        return HStack(spacing: Space.medium) {
            HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
                VStack(alignment: .trailing, spacing: Space.hairline) {
                    Text(meeting.start)
                    Text(meeting.end).foregroundStyle(.secondary)
                }
                .font(.subheadline.monospacedDigit())
                VStack(alignment: .leading, spacing: Space.hairline) {
                    Text(model.title(meeting, portal)).fontWeight(mine ? .semibold : .regular).lineLimit(2)
                    Text(model.place(meeting, portal)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            AvatarStack(people: model.people(meeting, portal))
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityValue(mine ? "我的" : "")
    }
}

func price(_ value: Double) -> String { "$\(Int(value))" }
