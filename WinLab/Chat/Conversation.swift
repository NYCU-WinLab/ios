import PhotosUI
import SwiftUI
import ZyxUI

struct ConversationScreen: View {
    @Environment(Portal.self) private var portal
    @Environment(Calls.self) private var calls
    @Environment(\.scenePhase) private var phase
    @State private var model: ConversationModel
    @State private var draft = ""
    @State private var photos: [PhotosPickerItem] = []
    @State private var images: [UIImage] = []
    @State private var replyTo: Message?
    @State private var viewing: UIImage?
    @FocusState private var typing: Bool
    private static let quick = ["👍", "❤️", "😂", "😮", "🙏"]

    /// Where the timeline is: the newest message, or where the member left this conversation before. A typed
    /// position, so it follows the messages' ids as the member scrolls.
    @State private var position: ScrollPosition
    /// The lowest message in sight, as the timeline reports it.
    @State private var lowestInSight: String?
    #if DEBUG
    @State private var scrollLog = ""
    #endif

    init(channel: Channel) {
        let model = Conversations.shared.model(for: channel)
        _model = State(initialValue: model)
        var position = ScrollPosition(idType: String.self, edge: .bottom)
        if let id = model.readingAt { position.scrollTo(id: id, anchor: .bottom) }
        _position = State(initialValue: position)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Nothing until the first page is here, so the timeline appears at its newest message instead of
            // scrolling there; a conversation opened before shows at once where the member left it.
            if model.loaded {
                timeline
            } else {
                Color.clear
            }
            composer
        }
        .navigationTitle(model.channel.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("通話", systemImage: "phone") {
                    Task { await calls.start(model.channel, portal: portal) }
                }
                .disabled(calls.current != nil)
            }
        }
        .overlay {
            if let failed = model.failed, model.messages.isEmpty {
                ContentUnavailableView(failed, systemImage: "exclamationmark.bubble")
            }
        }
        .task { await model.reload(portal) }
        .task {
            for await change in portal.changes() where change.hasPrefix("chat:") || change == "reconnected" {
                await model.reload(portal)
            }
        }
        .onChange(of: phase) { _, now in if now == .active { Task { await model.reload(portal) } } }
        .onChange(of: photos) { _, items in
            Task {
                var loaded: [UIImage] = []
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        loaded.append(image)
                    }
                }
                withAnimation(.snappy) { images = loaded }
            }
        }
        .fullScreenCover(item: Binding(get: { viewing.map(Viewed.init) }, set: { viewing = $0?.image })) { viewed in
            PhotoViewer(image: viewed.image)
        }
    }

    private var timeline: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if model.hasOlder && !model.messages.isEmpty {
                    ProgressView()
                        .padding(Space.medium)
                        .task { await model.loadOlder(portal) }
                }
                ForEach(Array(model.messages.enumerated()), id: \.element.id) { index, message in
                    row(message, index: index)
                }
                ForEach(model.pending) { item in pendingRow(item) }
                Color.clear.frame(height: Space.section).id("end")
            }
            .scrollTargetLayout()
            .padding(.horizontal, Space.large)
        }
        .scrollPosition($position, anchor: .bottom)
        .scrollDismissesKeyboard(.interactively)
        .onTapGesture { typing = false }
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.visibleRect.maxY >= geometry.contentSize.height - Metrics.followSlack
        } action: { _, atBottom in
            model.atBottom = atBottom
        }
        // Where the member stopped scrolling is where this conversation opens next time.
        .onScrollTargetVisibilityChange(idType: String.self) { visible in
            lowestInSight = visible.last { $0 != "end" }
        }
        .onScrollPhaseChange { _, phase in
            #if DEBUG
            scrollLog = "phase=\(phase) user=\(position.isPositionedByUser) bottom=\(model.atBottom) "
                + "id=\(position.viewID(type: String.self) ?? "nil") seen=\(lowestInSight ?? "nil")"
            #endif
            guard phase == .idle else { return }
            model.readingAt = model.atBottom ? nil : lowestInSight
        }
        // A new message follows only when the newest was in sight; one's own message always shows.
        .onChange(of: model.messages.last?.id) { _, _ in
            if model.atBottom { withAnimation(.snappy) { position.scrollTo(edge: .bottom) } }
        }
        .onChange(of: model.pending.count) { old, new in
            guard new > old else { return }
            model.readingAt = nil
            withAnimation(.snappy) { position.scrollTo(edge: .bottom) }
        }
        #if DEBUG
        .accessibilityValue("\(model.readingAt ?? "newest") | \(scrollLog)")
        #endif
        .accessibilityIdentifier("timeline")
    }

    // MARK: Rows

    @ViewBuilder
    private func row(_ message: Message, index: Int) -> some View {
        let before = index > 0 ? model.messages[index - 1] : nil
        let after = index + 1 < model.messages.count ? model.messages[index + 1] : nil
        let side: Side = message.author?.id == myID ? .mine : .theirs
        let joinsBefore = before.map { close($0, message) } ?? false
        let joinsAfter = after.map { close(message, $0) } ?? false
        VStack(spacing: Space.tight) {
            if before.map({ message.at.timeIntervalSince($0.at) >= 15 * 60 }) ?? true {
                Text(message.at.chatTime)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Space.small)
            }
            if message.system != nil {
                Text(message.body)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            } else if let call = message.call {
                CallRow(call: call, author: message.author) {
                    Task { await calls.join(call.id, channel: model.channel, portal: portal) }
                }
                .chatSide(side)
            } else {
                // In a channel, others' runs start with their picture and name, as on the website.
                let named = side == .theirs && !model.channel.isDM
                HStack(alignment: .top, spacing: Space.small) {
                    if named {
                        if joinsBefore {
                            Color.clear.frame(width: Metrics.messageAvatar, height: 0)
                        } else {
                            Avatar(person: message.author, size: Metrics.messageAvatar)
                        }
                    }
                    VStack(alignment: side == .mine ? .trailing : .leading, spacing: Space.tight) {
                        if named && !joinsBefore {
                            Text(message.author?.display_name ?? "已離開的成員")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, Space.large)
                        }
                        bubble(message, side: side, run: Run(before: joinsBefore, after: joinsAfter))
                        if !message.reactions.isEmpty { reactions(message) }
                    }
                }
                .chatSide(side)
            }
        }
        .padding(.top, joinsBefore ? Space.tight : Space.medium)
        .id(message.id)
    }

    private func bubble(_ message: Message, side: Side, run: Run) -> some View {
        Bubble(side: side, run: run) {
            VStack(alignment: .leading, spacing: Space.small) {
                if let reply = message.reply_to {
                    HStack(spacing: Space.small) {
                        Capsule().fill(.secondary).frame(width: Metrics.quoteBar)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(reply.author ?? "").font(.caption.weight(.semibold))
                            Text(reply.deleted ? "已刪除的訊息" : reply.text).font(.caption).lineLimit(2)
                        }
                        .foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(message.attachments.filter(\.isImage)) { attachment in
                    RemotePicture(attachment: attachment) { viewing = $0 }
                }
                ForEach(message.attachments.filter { !$0.isImage }) { file in
                    Label(file.name, systemImage: "doc").font(.callout)
                }
                if message.deleted {
                    Text("已刪除的訊息").italic().foregroundStyle(.secondary)
                } else if !message.body.isEmpty {
                    MessageText(text: message.body)
                }
            }
        }
        .contextMenu {
            ControlGroup {
                ForEach(Self.quick, id: \.self) { emoji in
                    Button(emoji) { Task { await model.react(portal, message, emoji) } }
                }
            }
            Button("回覆", systemImage: "arrowshape.turn.up.left") {
                withAnimation(.snappy) { replyTo = message }
                typing = true
            }
            if !message.body.isEmpty {
                Button("拷貝", systemImage: "doc.on.doc") { UIPasteboard.general.string = message.body }
            }
        }
    }

    private func reactions(_ message: Message) -> some View {
        HStack(spacing: Space.tight) {
            ForEach(message.reactions, id: \.emoji) { reaction in
                Button {
                    Task { await model.react(portal, message, reaction.emoji) }
                } label: {
                    Text("\(reaction.emoji) \(reaction.count)")
                        .font(.footnote.monospacedDigit())
                        .padding(.horizontal, Space.small)
                        .padding(.vertical, Space.hairline)
                        .background(reaction.mine ? AnyShapeStyle(Color.blue.opacity(0.2)) : AnyShapeStyle(.fill.tertiary),
                                    in: .capsule)
                }
                .buttonStyle(.plain)
                .tapTarget()
                .accessibilityLabel("\(reaction.emoji) \(reaction.count) 人")
            }
        }
    }

    private func pendingRow(_ item: ConversationModel.Pending) -> some View {
        VStack(alignment: .trailing, spacing: Space.tight) {
            Bubble(side: .mine) {
                VStack(alignment: .leading, spacing: Space.small) {
                    ForEach(Array(item.images.enumerated()), id: \.offset) { _, image in
                        Image(uiImage: image).resizable().scaledToFit()
                            .frame(maxWidth: Control.photoWidth, maxHeight: Control.photoHeight)
                            .clipShape(.rect(cornerRadius: Corner.inner))
                    }
                    if !item.body.isEmpty { MessageText(text: item.body) }
                }
            }
            .opacity(item.failed ? 1 : 0.6)
            if item.failed {
                HStack(spacing: Space.medium) {
                    Text("沒送出").foregroundStyle(.red)
                    Button("重試") { Task { await model.retry(portal, item.id) } }.tapTarget(Space.medium)
                    Button("刪除", role: .destructive) { model.discard(item.id) }.tapTarget(Space.medium)
                }
                .font(.footnote)
            }
        }
        .chatSide(.mine)
        .padding(.top, Space.medium)
    }

    // MARK: Composer

    private var composer: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            if let reply = replyTo {
                HStack {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("回覆 \(reply.author?.display_name ?? "")").font(.caption.weight(.semibold))
                        Text(reply.body).font(.caption).lineLimit(1)
                    }
                    .foregroundStyle(.secondary)
                    Spacer()
                    Button("取消回覆", systemImage: "xmark") { withAnimation(.snappy) { replyTo = nil } }
                        .labelStyle(.iconOnly)
                        .frame(minWidth: Metrics.tap, minHeight: Metrics.tap)
                }
                .padding(.horizontal, Space.small)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if !images.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(Array(images.enumerated()), id: \.offset) { _, image in
                            Image(uiImage: image).resizable().scaledToFill()
                                .frame(width: Metrics.thumbnail, height: Metrics.thumbnail)
                                .clipShape(.rect(cornerRadius: Corner.inner))
                        }
                    }
                }
            }
            // The website's composer on a phone: one 40 pt row in a 48 pt box with a 20 pt corner, 16 pt text
            // that grows to 8 lines, the + quiet at the left and the send button filled only when there is
            // something to send.
            HStack(alignment: .bottom, spacing: Space.tight) {
                PhotosPicker(selection: $photos, maxSelectionCount: 10, matching: .images) {
                    Image(systemName: "plus")
                        .font(.system(size: Metrics.composerText + Space.tight))
                        .foregroundStyle(.secondary)
                        .frame(width: Control.field, height: Control.field)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .tapTarget(Space.tight)
                .accessibilityLabel("加照片")
                TextField("訊息", text: $draft, axis: .vertical)
                    .font(.system(size: Metrics.composerText))
                    .lineLimit(1...Metrics.composerLines)
                    .focused($typing)
                    .padding(.vertical, Space.small)
                    .frame(minHeight: Control.field)
                    .accessibilityIdentifier("composer")
                Button {
                    send()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: Metrics.composerText + Space.tight, weight: .semibold))
                        .foregroundStyle(ready ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                        .frame(width: Control.field, height: Control.field)
                        .background(ready ? AnyShapeStyle(Color("Brand")) : AnyShapeStyle(.fill.tertiary),
                                    in: .rect(cornerRadius: Corner.bubble - Space.tight))
                }
                .buttonStyle(.plain)
                .tapTarget(Space.tight)
                .disabled(!ready)
                .accessibilityLabel("傳送")
            }
        }
        .padding(Space.tight)
        .glass(corner: Corner.bubble)
        .padding(.horizontal, Space.medium)
        .padding(.bottom, Space.small)
    }

    /// Text or photos to send.
    private var ready: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !images.isEmpty }

    private func send() {
        let body = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let sent = images, reply = replyTo
        draft = ""
        photos = []
        withAnimation(.snappy) {
            images = []
            replyTo = nil
        }
        Task { await model.send(portal, body: body, images: sent, replyTo: reply) }
    }

    // MARK: Helpers

    private var myID: String? { portal.me?.id }

    /// Two messages of one person within 3 minutes read as one run.
    private func close(_ a: Message, _ b: Message) -> Bool {
        a.author?.id == b.author?.id && a.system == nil && b.system == nil && a.call == nil && b.call == nil
            && b.at.timeIntervalSince(a.at) < 180
    }
}

private struct Viewed: Identifiable {
    let image: UIImage
    var id: ObjectIdentifier { ObjectIdentifier(image) }
}

/// A picture in a bubble: as wide as the bubble allows up to `Control.photoWidth`, in proportion, with a gray box of
/// that size while it loads.
struct RemotePicture: View {
    @Environment(Portal.self) private var portal
    let attachment: Attachment
    let open: (UIImage) -> Void
    @State private var image: UIImage?

    var body: some View {
        let ratio = (attachment.width ?? 4) / max(attachment.height ?? 3, 1)
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
                    .onTapGesture { open(image) }
            } else {
                Rectangle().fill(.fill.secondary).aspectRatio(ratio, contentMode: .fit)
            }
        }
        .frame(maxWidth: Control.photoWidth, maxHeight: Control.photoHeight)
        .clipShape(.rect(cornerRadius: Corner.inner))
        .accessibilityLabel("圖片 \(attachment.name)")
        .task { image = await Pictures.shared.image(attachment.id, portal: portal) }
    }
}

/// A picture full screen on black: a tap or the close button closes it, a pinch zooms.
struct PhotoViewer: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss
    @State private var zoom: CGFloat = 1

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            Image(uiImage: image).resizable().scaledToFit()
                .scaleEffect(zoom)
                .gesture(MagnifyGesture().onChanged { zoom = max(1, $0.magnification) }
                    .onEnded { _ in withAnimation(.snappy) { zoom = 1 } })
                .onTapGesture { dismiss() }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            RoundButton(systemImage: "xmark", label: "關閉") { dismiss() }
                .padding(Space.edge)
        }
    }
}

/// A call's card on the timeline: going on (with 加入), or how it ended.
struct CallRow: View {
    let call: CallCard
    let author: Person?
    let join: () -> Void

    var body: some View {
        Bubble(side: .theirs) {
            HStack(spacing: Space.medium) {
                Image(systemName: call.live ? "phone.fill" : "phone")
                    .foregroundStyle(call.live ? .green : .secondary)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.body.weight(.semibold))
                    Text(author?.display_name ?? "").font(.caption).foregroundStyle(.secondary)
                }
                if call.live {
                    Button("加入", action: join)
                        .buttonStyle(.glassProminent)
                        .tint(.green)
                }
            }
        }
    }

    private var title: String {
        switch call.state {
        case "ringing": "響鈴中"
        case "active": "通話中"
        case "missed": "未接來電"
        case "declined": "已拒接"
        case "cancelled": "已取消"
        default: call.minutes.map { "通話 \(max(1, Int($0.rounded()))) 分鐘" } ?? "通話已結束"
        }
    }
}

extension Date {
    /// The quiet line above a message after a pause: 今天 上午 10:32, 昨天, a weekday within a week, then the date.
    var chatTime: String {
        let calendar = Calendar.current
        let time = formatted(date: .omitted, time: .shortened)
        if calendar.isDateInToday(self) { return "今天 \(time)" }
        if calendar.isDateInYesterday(self) { return "昨天 \(time)" }
        if let days = calendar.dateComponents([.day], from: self, to: .now).day, days < 7 {
            return "\(formatted(.dateTime.weekday(.wide))) \(time)"
        }
        return formatted(date: .abbreviated, time: .shortened)
    }
}

