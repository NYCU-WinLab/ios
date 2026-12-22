import Foundation

// The parts of the portal's bento, meeting and door actions Today shows (portal contract/actions.json).
// nonisolated: Today reads them with async let, off the main actor.

nonisolated struct BentoOrderList: Decodable {
    struct Order: Decodable, Identifiable {
        let id: String
        let date: String
        let status: String
        let restaurant: String
    }
    let orders: [Order]
}

/// get_bento_order: one order, its menu and every line.
nonisolated struct BentoOrder: Decodable {
    struct Info: Decodable {
        let id: String
        let date: String
        let status: String
        let closesAt: Date?
    }
    struct Restaurant: Decodable {
        let name: String?
    }
    struct Dish: Decodable, Identifiable, Hashable {
        let id: String
        let category: String
        let name: String
        let price: Double
        let rating: Double?
    }
    struct Group: Decodable, Identifiable, Hashable {
        struct Value: Decodable, Identifiable, Hashable {
            let id: String
            let label: String
            let priceDelta: Double
        }
        let id: String
        let name: String
        let required: Bool
        let multiple: Bool
        let values: [Value]
    }
    struct Line: Decodable, Identifiable {
        struct Option: Decodable {
            let label: String
        }
        let id: String
        let userId: String
        let name: String
        let options: [Option]
        let price: Double
    }
    struct ToRate: Decodable, Identifiable {
        let menuItemId: String
        let name: String
        var id: String { menuItemId }
    }

    let order: Info
    let restaurant: Restaurant
    let menu: [Dish]
    let optionGroups: [Group]
    let lines: [Line]
    let toRate: [ToRate]

    var open: Bool { order.status == "open" }
}

/// list_meetings: bookings through the portal, the weekly lab meeting among them.
nonisolated struct MeetingList: Decodable {
    struct Booking: Decodable, Identifiable {
        struct Attendee: Decodable {
            let username: String?
        }
        let id: String
        let title: String
        let date: String
        let startTime: String
        let endTime: String
        let room: String?
        let online: Bool
        let status: String
        let attendees: [Attendee]
        let labMeetingId: String?
        let requestedBy: String

        /// "14:00" from "14:00" or "14:00:00".
        var start: String { String(startTime.prefix(5)) }
        var end: String { String(endTime.prefix(5)) }
    }
    let bookings: [Booking]
}

nonisolated struct DoorStatus: Decodable {
    let configured: Bool
    let online: Bool
}
