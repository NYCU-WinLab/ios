import SwiftUI
import ZyxUI

/// What Today reads: today's lunch order, today's meetings, whether the door answers, and who the member is.
@Observable
final class TodayModel {
    private(set) var order: BentoOrder?
    private(set) var meetings: [MeetingList.Booking] = []
    private(set) var door: DoorStatus?
    private(set) var failed: String?
    private(set) var loaded = false

    func load(_ portal: Portal) async {
        await portal.loadMe()
        let today = Self.today
        async let orders = portal.run("list_bento_orders", ["limit": 5], as: BentoOrderList.self)
        async let booked = portal.run("list_meetings", ["date": today, "days": 1], as: MeetingList.self)
        async let door = portal.run("get_door_status", as: DoorStatus.self)
        do {
            let todays = try await orders.orders.filter { $0.date == today }
            if let pick = todays.first(where: { $0.status == "open" }) ?? todays.first {
                order = try await portal.run("get_bento_order", ["orderId": pick.id], as: BentoOrder.self)
            } else {
                order = nil
            }
            meetings = try await booked.bookings.filter { $0.status != "cancelled" }
            self.door = try? await door
            failed = nil
        } catch { failed = error.localizedDescription }
        loaded = true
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
    @State private var asking = false
    @State private var opening = false
    @State private var opened = false
    @State private var ordering = false
    @State private var failed: String?

    var body: some View {
        NavigationStack {
            List {
                if model.door?.configured == true {
                    Section { doorButton }
                }
                bento
                meetings
            }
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

    // MARK: Door

    /// Opening the door acts on the lab: a tap asks, and only the dialog's button opens it.
    private var doorButton: some View {
        Button {
            asking = true
        } label: {
            Label(opened ? "門已打開" : opening ? "開門中…" : "開門",
                  systemImage: opened ? "door.left.hand.open" : "door.left.hand.closed")
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: Metrics.doorButton)
        }
        .buttonStyle(.glassProminent)
        .tint(Color("Brand"))
        .disabled(opening || opened || model.door?.online == false)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .accessibilityIdentifier("door")
        // An alert, not a popover: it centres the question and always shows 取消 beside 開門.
        .alert("打開實驗室的門？", isPresented: $asking) {
            Button("取消", role: .cancel) {}
            Button("開門") { openDoor() }
        }
    }

    private func openDoor() {
        opening = true
        Task {
            do {
                try await portal.send("open_door")
                withAnimation { opened = true }
                try? await Task.sleep(for: .seconds(5))
                withAnimation { opened = false }
            } catch { failed = error.localizedDescription }
            opening = false
        }
    }

    // MARK: Bento

    @ViewBuilder private var bento: some View {
        Section("便當") {
            if let order = model.order {
                let mine = model.mine(portal.me)
                HStack {
                    Text(order.restaurant.name ?? "便當").font(.headline)
                    Spacer()
                    Text(order.open ? "點餐中" : "已送單").font(.subheadline).foregroundStyle(.secondary)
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
                HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
                    VStack(alignment: .trailing, spacing: Space.hairline) {
                        Text(meeting.start)
                        Text(meeting.end).foregroundStyle(.secondary)
                    }
                    .font(.subheadline.monospacedDigit())
                    VStack(alignment: .leading, spacing: Space.hairline) {
                        Text(meeting.title).fontWeight(mine(meeting) ? .semibold : .regular)
                        Text(meeting.room ?? "線上").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    if mine(meeting) {
                        Image(systemName: "person.fill")
                            .foregroundStyle(Color("Brand"))
                            .accessibilityLabel("我的")
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// The member booked it, or is on it: the lab meeting counts for everyone.
    private func mine(_ meeting: MeetingList.Booking) -> Bool {
        guard let me = portal.me else { return false }
        return meeting.labMeetingId != nil || meeting.requestedBy == me.id
            || meeting.attendees.contains { $0.username != nil && $0.username == me.username }
    }
}

func price(_ value: Double) -> String { "$\(Int(value))" }
