import PhotosUI
import QuickLook
import SwiftUI
import WinLabUI

struct ConversationScreen: View {
    @Environment(Portal.self) private var portal
    @Environment(Calls.self) private var calls
    @Environment(ChannelsModel.self) private var channels: ChannelsModel?
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var model: ConversationModel
    @State private var draft = ""
    @State private var photos: [PhotosPickerItem] = []
    @State private var images: [UIImage] = []
    @State private var replyTo: Message?
    @State private var viewing: UIImage?
    /// A file from a message, downloaded, in Quick Look (its share button saves it to Files).
    @State private var previewing: URL?
    @State private var picking = false
    @State private var details = false
    @FocusState private var typing: Bool
    private static let quick = ["👍", "❤️", "😂", "😮", "🙏"]

    /// Where the timeline opens: the newest message, or where the member left this conversation before.
    @State private var position: ScrollPosition
    /// Where the member left this conversation, until the timeline knows its height; hidden till then.
    @State private var restoring: CGFloat?

    init(channel: Channel) {
        let model = Conversations.shared.model(for: channel)
        _model = State(initialValue: model)
        // Opening at the newest message starts at the bottom edge; going back to a kept place must not, or the edge,
        // applied once the content is ready, wins over it.
        _position = State(initialValue: model.readingAt == nil
            ? ScrollPosition(idType: String.self, edge: .bottom) : ScrollPosition(idType: String.self))
        _restoring = State(initialValue: model.readingAt)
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
        .conversationHeader(name: model.channel.name, unread: othersUnread, back: { dismiss() }, details: { details = true }) {
            ConversationPicture(channel: model.channel, size: ChatSize.headerAvatar)
        } trailing: {
            Button("通話", systemImage: "phone") {
                Task { await calls.start(model.channel, portal: portal) }
            }
            .disabled(calls.current != nil)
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
        .sheet(isPresented: $picking) { picker }
        .quickLookPreview($previewing)
        .sheet(isPresented: $details) { ConversationDetails(channel: model.channel) }
        .fullScreenCover(item: Binding(get: { viewing.map(Viewed.init) }, set: { viewing = $0?.image })) { viewed in
            PhotoViewer(image: viewed.image)
        }
    }

    // MARK: Header

    /// What the back button carries: the unread messages of the other conversations.
    private var othersUnread: Int {
        guard let channels else { return 0 }
        return channels.channels.filter { $0.id != model.channel.id }.reduce(0) { $0 + $1.shownUnread }
    }

    // MARK: Timeline

    private var timeline: some View {
        ScrollView {
            // A plain stack: a lazy one re-estimated its rows forever while scrolling up (sampled on CI). Pages of 50
            // stay cheap to lay out in full.
            VStack(spacing: 0) {
                if model.hasOlder && !model.messages.isEmpty {
                    ProgressView().padding(Space.medium)
                }
                ForEach(Array(model.messages.enumerated()), id: \.element.id) { index, message in
                    row(message, index: index)
                }
                ForEach(model.pending) { item in pendingRow(item) }
                Color.clear.frame(height: Space.medium).id("end")
            }
            .scrollTargetLayout()
        }
        // Margins of the scroll content, not padding around it: the content stays as wide as the screen, so
        // scrolling to the bottom edge never shifts it sideways.
        .contentMargins(.horizontal, Space.medium, for: .scrollContent)
        .scrollEdgeEffectStyle(.soft, for: .top)
        // The header's picture and name hang below the bar: the oldest message starts clear of them.
        .contentMargins(.top, ChatSize.headerClearance, for: .scrollContent)
        .scrollPosition($position, anchor: .bottom)
        .scrollDismissesKeyboard(.interactively)
        .onTapGesture { typing = false }
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.visibleRect.maxY >= geometry.contentSize.height - Metrics.followSlack
        } action: { _, atBottom in
            model.atBottom = atBottom
        }
        // Older messages load when the member scrolls near the top, then the timeline stays on what was first.
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentSize.height > geometry.containerSize.height
                && geometry.visibleRect.minY < geometry.containerSize.height / 2
        } action: { _, near in
            guard near, restoring == nil else { return }
            Task {
                if let first = await model.loadOlder(portal) { position.scrollTo(id: first, anchor: .top) }
            }
        }
        // Only a scroll by the member moves the place kept: the first layout and the app's own scrolls do not.
        .onScrollPhaseChange { old, phase in
            guard phase == .idle, old == .interacting || old == .decelerating else { return }
            model.readingAt = model.atBottom ? nil : model.fromEnd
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
        // UI tests read where the conversation would open again.
        .accessibilityValue(model.readingAt.map { "from end \(Int($0))" } ?? "newest")
        #endif
        // Track the distance from the end, and go back to the kept one as soon as the height is known.
        .onScrollGeometryChange(for: [CGFloat].self) { geometry in
            [geometry.contentSize.height, geometry.containerSize.height, geometry.visibleRect.maxY]
        } action: { old, now in
            let (height, screen, bottom) = (now[0], now[1], now[2])
            // The keyboard and the list move together: when the screen's room changes at the newest message, the
            // newest stays just above the input.
            if screen != old[1], old[0] - old[2] <= Metrics.followSlack, restoring == nil {
                position.scrollTo(edge: .bottom)
            }
            model.fromEnd = max(0, height - bottom)
            // Whatever else settles the first layouts, hold the kept place until the timeline shows.
            guard let distance = restoring, height > screen, abs(model.fromEnd - distance) > 20 else { return }
            position.scrollTo(y: max(0, height - screen - distance))
        }
        .task(id: restoring == nil) {
            guard restoring != nil else { return }
            try? await Task.sleep(for: .milliseconds(400))
            restoring = nil
        }
        .opacity(restoring == nil ? 1 : 0)
        .accessibilityIdentifier("timeline")
    }

    // MARK: Rows

    @ViewBuilder
    private func row(_ message: Message, index: Int) -> some View {
        let before = index > 0 ? model.messages[index - 1] : nil
        let after = index + 1 < model.messages.count ? model.messages[index + 1] : nil
        let side: Side = message.author?.id == myID ? .mine : .theirs
        let timed = before.map { Self.pause($0, message) } ?? true
        let firstOfRun = timed || !(before.map { Self.sameRun($0, message) } ?? false)
        let lastOfRun = after.map { Self.pause(message, $0) || !Self.sameRun(message, $0) } ?? true
        VStack(spacing: Space.hairline) {
            if timed { TimeLine(message.at) }
            if message.system != nil {
                SystemLine(message.body)
            } else if let call = message.call {
                CallRow(call: call, author: message.author) {
                    Task { await calls.join(call.id, channel: model.channel, portal: portal) }
                }
                .chatSide(side)
                .padding(.vertical, Space.tight)
            } else {
                // In a channel, received runs carry the sender's name over the first bubble and their picture
                // beside the last, as a group in Messages.
                let group = side == .theirs && !model.channel.isDM
                VStack(alignment: side == .mine ? .trailing : .leading, spacing: Space.hairline) {
                    if group && firstOfRun {
                        SenderName(message.author?.display_name ?? "已離開的成員")
                    }
                    HStack(alignment: .bottom, spacing: Space.small) {
                        if group {
                            if lastOfRun {
                                PersonAvatar(person: message.author, size: ChatSize.runAvatar)
                            } else {
                                Color.clear.frame(width: ChatSize.runAvatar, height: 1)
                            }
                        }
                        content(message, side: side)
                    }
                }
                .chatSide(side)
                .padding(.top, firstOfRun && !timed ? ChatSize.speakerGap - ChatSize.runGap : 0)
            }
        }
        .padding(.bottom, ChatSize.runGap)
        .id(message.id)
    }

    /// One message in the bubble column: its words in a bubble (or the card its kind draws), then its pictures,
    /// maps, cards and files, then how people reacted.
    private func content(_ message: Message, side: Side) -> some View {
        let web = webAddress(portal, channel: model.channel.id, seq: message.seq)
        let pictures = message.attachments.filter(\.isImage)
        let files = message.attachments.filter { !$0.isImage }
        let maps = message.deleted ? [] : MapCard.links(message.body)
        let refs = message.deleted ? [] : message.refs ?? []
        return VStack(alignment: side == .mine ? .trailing : .leading, spacing: Space.tight) {
            if message.deleted {
                MessageBubble(side: side) { Text("已刪除的訊息").italic().opacity(0.7) }
            } else if let notice = message.announcement {
                AnnouncementCard(title: message.thread_title, words: message.body, unread: notice.unread)
            } else if let task = message.task {
                TaskCard(title: message.thread_title ?? message.body, status: task.status, due: task.due_on,
                         assignees: task.assignees.map(\.display_name)) { openURL(web) }
                if message.thread_title != nil && !message.body.isEmpty {
                    words(message, side: side)
                }
            } else if let poll = message.poll {
                PollCard(question: message.body,
                         options: poll.options.map { .init(id: $0.id, text: $0.text, count: $0.count, mine: $0.mine) },
                         voters: poll.voters, multiple: poll.multiple, closed: poll.closed, closes: poll.closes_at) { ids in
                    Task { await model.vote(portal, message, ids) }
                }
            } else if !message.body.isEmpty || message.reply_to != nil {
                words(message, side: side)
            } else if pictures.isEmpty && files.isEmpty && refs.isEmpty {
                // A kind this version does not draw: say so, and open it on the website.
                Button { openURL(web) } label: {
                    CardFrame {
                        Label("在網頁上看這則訊息", systemImage: "safari")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(Color.brand)
                            .padding(Space.large)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("fallback")
            }
            ForEach(pictures) { attachment in
                RemotePicture(attachment: attachment) { viewing = $0 }
            }
            ForEach(maps, id: \.self) { link in MapCard(link: link) }
            ForEach(refs, id: \.self) { ref in ObjectCard(message: message.id, ref: ref, fallback: web) }
            ForEach(files) { file in
                FileCard(name: file.name, isPDF: file.content_type == "application/pdf",
                         status: FileDownloads.shared.state(file).card) {
                    FileDownloads.shared.open(file, portal: portal) { url in
                        // Cleared first: the same file again is a change, so Quick Look opens it again. A file
                        // already downloaded opens within the tap: wait for the tap to end, or Quick Look takes it
                        // as a tap on its title and opens the rename menu with the keyboard.
                        previewing = nil
                        Task {
                            try? await Task.sleep(for: .milliseconds(300))
                            previewing = url
                        }
                    }
                }
            }
            if message.edited_at != nil && !message.deleted {
                Text("已編輯").font(.caption2).foregroundStyle(.secondary).padding(.horizontal, Space.small)
            }
            if let replies = message.replies, replies.count > 0 {
                Button("\(replies.count) 則回覆") { openURL(web) }
                    .font(.caption.weight(.semibold))
                    .tint(Color.brand)
                    .padding(.horizontal, Space.small)
            }
            if !message.reactions.isEmpty { reactions(message) }
        }
        .contextMenu { menu(message) }
    }

    private func words(_ message: Message, side: Side) -> some View {
        MessageBubble(side: side) {
            VStack(alignment: .leading, spacing: Space.tight) {
                if let reply = message.reply_to {
                    ReplyQuote(author: reply.author ?? "", text: reply.deleted ? "已刪除的訊息" : reply.text)
                }
                if !message.body.isEmpty { MessageText(text: message.body) }
            }
        }
    }

    @ViewBuilder private func menu(_ message: Message) -> some View {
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
        Button("在網頁上開啟", systemImage: "safari") {
            openURL(webAddress(portal, channel: model.channel.id, seq: message.seq))
        }
    }

    private func reactions(_ message: Message) -> some View {
        Reactions(message.reactions.map { .init(emoji: $0.emoji, count: $0.count, mine: $0.mine) }) { emoji in
            Task { await model.react(portal, message, emoji) }
        }
    }

    private func pendingRow(_ item: ConversationModel.Pending) -> some View {
        VStack(alignment: .trailing, spacing: Space.tight) {
            ForEach(Array(item.images.enumerated()), id: \.offset) { _, image in
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(maxWidth: Control.photoWidth, maxHeight: Control.photoHeight)
                    .clipShape(.rect(cornerRadius: Corner.card, style: .continuous))
            }
            if !item.body.isEmpty {
                MessageBubble(side: .mine) { MessageText(text: item.body) }
            }
            if item.failed {
                HStack(spacing: Space.medium) {
                    Text("沒送出").foregroundStyle(.red)
                    Button("重試") { Task { await model.retry(portal, item.id) } }.tapTarget(Space.medium)
                    Button("刪除", role: .destructive) { model.discard(item.id) }.tapTarget(Space.medium)
                }
                .font(.footnote)
            }
        }
        .opacity(item.failed ? 1 : 0.6)
        .chatSide(.mine)
        .padding(.top, Space.hairline)
    }

    // MARK: Composer

    /// The input row of Messages (WinLabUI's `Composer`).
    private var composer: some View {
        Composer(text: $draft, typing: $typing, images: images,
                 reply: replyTo.map { .init(author: $0.author?.display_name ?? "", text: $0.body) },
                 plus: {
                     typing = false
                     picking = true
                 },
                 removeImage: remove,
                 cancelReply: { withAnimation(.snappy) { replyTo = nil } },
                 send: send)
    }

    /// The photo library as a sheet in place of the keyboard: a grid, picked photos numbered in order.
    private var picker: some View {
        PhotosPicker(selection: $photos, maxSelectionCount: 10, selectionBehavior: .ordered, matching: .images,
                     photoLibrary: .shared()) {
            Text("照片")
        }
        .photosPickerStyle(.inline)
        .photosPickerAccessoryVisibility(.hidden, edges: .bottom)
        .ignoresSafeArea(edges: .bottom)
        .presentationDetents([.height(Metrics.pickerHeight), .large])
        .presentationDragIndicator(.visible)
    }

    private func remove(_ index: Int) {
        withAnimation(.snappy) {
            images.remove(at: index)
            if index < photos.count { photos.remove(at: index) }
        }
    }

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

    /// A time line goes between two messages more than 15 minutes apart.
    private static func pause(_ a: Message, _ b: Message) -> Bool { b.at.timeIntervalSince(a.at) >= 15 * 60 }

    /// Messages of one person read as one run until a time line, a line nobody said or a call breaks it.
    private static func sameRun(_ a: Message, _ b: Message) -> Bool {
        a.author?.id == b.author?.id && a.system == nil && b.system == nil && a.call == nil && b.call == nil
    }
}

/// The picture of a conversation: the other person's in a direct message, else the channel's symbol.
struct ConversationPicture: View {
    let channel: Channel
    let size: CGFloat

    var body: some View {
        if channel.isDM {
            PersonAvatar(person: channel.peer, size: size)
        } else {
            ChannelPicture(systemImage: channel.winlab == true ? "megaphone.fill" : channel.kind == "private" ? "lock.fill" : "number",
                           size: size)
        }
    }
}

/// What a tap on the conversation's name shows: its picture, name and topic, and the website.
struct ConversationDetails: View {
    @Environment(Portal.self) private var portal
    @Environment(\.openURL) private var openURL
    let channel: Channel

    var body: some View {
        VStack(spacing: Space.medium) {
            ConversationPicture(channel: channel, size: Metrics.signInMark * 0.6)
            Text(channel.name).font(.title2.weight(.semibold))
            if let topic = channel.topic, !topic.isEmpty {
                Text(topic).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: ChatSize.bubbleText)
            }
            Button("在網頁上開啟", systemImage: "safari") {
                openURL(portal.base.appending(path: "chat/\(channel.id)"))
            }
            .buttonStyle(.glass)
        }
        .padding(Space.section)
        .presentationDetents([.medium])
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
        .clipShape(.rect(cornerRadius: Corner.card, style: .continuous))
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
        MessageBubble(side: .theirs) {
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

/// Hiding the back button for the one that carries the unread count keeps the edge swipe that goes back.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}

extension FileDownloads.State {
    /// The same state as WinLabUI's file card draws it.
    var card: FileCard.Status {
        switch self {
        case .idle: .idle
        case .loading(let done): .loading(done)
        case .failed(let reason): .failed(reason)
        }
    }
}
