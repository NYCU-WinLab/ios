import SwiftUI
import WinLabUI

/// One of today's meetings: when, where, whose, the way in, the agenda and everyone in it.
struct MeetingSheet: View {
    @Environment(Portal.self) private var portal
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let meeting: MeetingList.Booking
    let model: TodayModel

    var body: some View {
        let people = model.people(meeting, portal)
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: Space.tight) {
                        Text(model.title(meeting, portal)).font(.title3.weight(.semibold))
                        Text("\(meeting.start) 到 \(meeting.end)").monospacedDigit().foregroundStyle(.secondary)
                        Text(model.place(meeting, portal)).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    if let link = meeting.link {
                        Button("加入", systemImage: "video") { openURL(link) }
                            .accessibilityIdentifier("join-meeting")
                    }
                }
                if let agenda = meeting.agenda, !agenda.isEmpty {
                    Section("議程") { Text(agenda) }
                }
                if !people.isEmpty {
                    Section("\(people.count) 人") {
                        ForEach(Array(people.enumerated()), id: \.offset) { _, person in
                            HStack(spacing: Space.medium) {
                                PersonAvatar(person: person)
                                Text(person.display_name)
                                Spacer(minLength: 0)
                                if model.presents(person, meeting) {
                                    Text("報告人").font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                            .accessibilityElement(children: .combine)
                            // From the names on every row: a first letter in a picture is text too, and pulls it.
                            .alignmentGuide(.listRowSeparatorLeading) { _ in Control.field + Space.medium }
                        }
                    }
                }
            }
            .navigationTitle("會議")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("關閉", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
