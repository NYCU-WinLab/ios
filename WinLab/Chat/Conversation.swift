import PhotosUI
import QuickLook
import SwiftUI
import ZyxUI

struct ConversationScreen: View {
    @Environment(Portal.self) private var portal
    @Environment(Calls.self) private var calls
    @Environment(ChannelsModel.self) private var channels: ChannelsModel?
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var model: ConversationModel
    @State private var draft = ""
    /// The input row's one-line height and the send button's inset, both growing with the reader's text size, so the
    /// button stays centred (MessageSpacing; checked by ComposerTests).
    @ScaledMetric(relativeTo: .body) private var inputHeight = Metrics.inputHeight
    @ScaledMetric(relativeTo: .body) private var sendInset = Metrics.sendInset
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
        .navigationBarBackButtonHidden()
        // No bar behind the header: the messages run under it and fade, as in Messages.
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        // Drawn by the centred picture and pill; the title still names the screen for VoiceOver and the tests.
        .navigationTitle(model.channel.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { header }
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

    /// As in Messages: a back button that carries the unread count, the conversation's picture centred with its
    /// name in a pill over its bottom edge (a tap shows details), the call button at the right.
    @ToolbarContentBuilder private var header: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { dismiss() } label: {
                HStack(spacing: Space.tight) {
                    Image(systemName: "chevron.left").fontWeight(.semibold)
                    if othersUnread > 0 {
                        Text("\(othersUnread)").monospacedDigit()
                    }
                }
            }
            .accessibilityLabel(othersUnread > 0 ? "返回，\(othersUnread) 則未讀" : "返回")
            .accessibilityIdentifier("back")
        }
        ToolbarItem(placement: .principal) {
            Button { details = true } label: {
                // The name's pill sits over the bottom of the picture, as in Messages.
                VStack(spacing: -Metrics.headerOverlap) {
                    ConversationPicture(channel: model.channel, size: Metrics.headerAvatar)
                    HStack(spacing: Space.tight) {
                        Text(model.channel.name).lineLimit(1)
                        Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(.secondary)
                    }
                    .font(.headline)
                    .padding(.horizontal, Space.medium)
                    .padding(.vertical, Space.tight)
                    .glassEffect(.regular, in: .capsule)
                }
                // Lower than the bar's middle, clear of the status bar, level with Messages'.
                .offset(y: Metrics.headerDrop)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.channel.name)
            .accessibilityIdentifier("conversation-title")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button("通話", systemImage: "phone") {
                Task { await calls.start(model.channel, portal: portal) }
            }
            .disabled(calls.current != nil)
        }
    }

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
        .contentMargins(.top, Metrics.headerDrop + Metrics.headerOverlap + Space.medium, for: .scrollContent)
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
            if timed {
                Text(message.at.chatTime)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, Space.medium)
                    .padding(.bottom, Space.small)
            }
            if message.system != nil {
                Text(message.body)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Space.small)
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
                        Text(message.author?.display_name ?? "已離開的成員")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.leading, Metrics.runAvatar + Space.small + MessageSpacing.bubbleHorizontal)
                            .accessibilityIdentifier("sender")
                    }
                    HStack(alignment: .bottom, spacing: Space.small) {
                        if group {
                            if lastOfRun {
                                Avatar(person: message.author, size: Metrics.runAvatar)
                            } else {
                                Color.clear.frame(width: Metrics.runAvatar, height: 1)
                            }
                        }
                        content(message, side: side)
                    }
                }
                .chatSide(side)
                .padding(.top, firstOfRun && !timed ? MessageSpacing.newRun : 0)
            }
        }
        .padding(.bottom, MessageSpacing.inRun)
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
                Bubble(side: side) { Text("已刪除的訊息").italic().opacity(0.7) }
            } else if let notice = message.announcement {
                AnnouncementCard(title: message.thread_title, words: message.body, unread: notice.unread)
            } else if let task = message.task {
                TaskCard(title: message.thread_title ?? message.body, task: task) { openURL(web) }
                if message.thread_title != nil && !message.body.isEmpty {
                    words(message, side: side)
                }
            } else if let poll = message.poll {
                PollCard(question: message.body, poll: poll) { ids in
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
                            .foregroundStyle(Color("Brand"))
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
                FileCard(file: file, state: FileDownloads.shared.state(file)) {
                    FileDownloads.shared.open(file, portal: portal) { url in
                        // Cleared first: the same file again is a change, so Quick Look opens it again.
                        previewing = nil
                        Task { previewing = url }
                    }
                }
            }
            if message.edited_at != nil && !message.deleted {
                Text("已編輯").font(.caption2).foregroundStyle(.secondary).padding(.horizontal, Space.small)
            }
            if let replies = message.replies, replies.count > 0 {
                Button("\(replies.count) 則回覆") { openURL(web) }
                    .font(.caption.weight(.semibold))
                    .tint(Color("Brand"))
                    .padding(.horizontal, Space.small)
            }
            if !message.reactions.isEmpty { reactions(message) }
        }
        .contextMenu { menu(message) }
    }

    private func words(_ message: Message, side: Side) -> some View {
        Bubble(side: side) {
            VStack(alignment: .leading, spacing: Space.tight) {
                if let reply = message.reply_to {
                    HStack(spacing: Space.small) {
                        Capsule().fill(.secondary).frame(width: Metrics.quoteBar)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(reply.author ?? "").font(.caption.weight(.semibold))
                            Text(reply.deleted ? "已刪除的訊息" : reply.text).font(.caption).lineLimit(2)
                        }
                        .opacity(0.8)
                    }
                    .fixedSize(horizontal: false, vertical: true)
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
        HStack(spacing: Space.tight) {
            ForEach(message.reactions, id: \.emoji) { reaction in
                Button {
                    Task { await model.react(portal, message, reaction.emoji) }
                } label: {
                    Text("\(reaction.emoji) \(reaction.count)")
                        .font(.footnote.monospacedDigit())
                        .padding(.horizontal, Space.small)
                        .padding(.vertical, Space.hairline)
                        .background(reaction.mine ? AnyShapeStyle(Color("Brand").opacity(0.2)) : AnyShapeStyle(.fill.tertiary),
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
            ForEach(Array(item.images.enumerated()), id: \.offset) { _, image in
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(maxWidth: Control.photoWidth, maxHeight: Control.photoHeight)
                    .clipShape(.rect(cornerRadius: Corner.bubble, style: .continuous))
            }
            if !item.body.isEmpty {
                Bubble(side: .mine) { MessageText(text: item.body) }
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

    /// The input row of Messages: a small round + at the left, then one capsule one line tall with the placeholder
    /// inside; picked photos sit in the top of the same capsule; the send button sits inside its right end, in the
    /// primary colour, only when there is something to send.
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
                .padding(.leading, inputHeight + Space.small + Space.medium)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            HStack(alignment: .bottom, spacing: Space.small) {
                Button {
                    typing = false
                    picking = true
                } label: {
                    Image(systemName: "plus")
                        .font(.title3.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(width: inputHeight, height: inputHeight)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                // The touch area reaches 44 pt (Metrics.tap) around the smaller circle.
                .tapTarget(max(0, (Metrics.tap - inputHeight) / 2))
                .accessibilityLabel("加照片")
                .accessibilityIdentifier("plus")
                VStack(alignment: .leading, spacing: 0) {
                    if !images.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: Space.small) {
                                ForEach(Array(images.enumerated()), id: \.offset) { index, image in
                                    Image(uiImage: image).resizable().scaledToFill()
                                        .frame(width: Metrics.thumbnail, height: Metrics.thumbnail)
                                        .clipShape(.rect(cornerRadius: Corner.inner, style: .continuous))
                                        .overlay(alignment: .topTrailing) {
                                            Button { remove(index) } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .symbolRenderingMode(.palette)
                                                    .foregroundStyle(.white, .black.opacity(0.6))
                                                    // About 20 pt drawn, 44 pt to the finger.
                                                    .tapTarget(Space.medium)
                                            }
                                            .buttonStyle(.plain)
                                            .padding(Space.tight)
                                            .accessibilityLabel("移除照片")
                                        }
                                }
                            }
                            .padding(Space.small)
                        }
                        Divider()
                    }
                    HStack(alignment: .bottom, spacing: Space.tight) {
                        TextField("訊息", text: $draft, axis: .vertical)
                            .lineLimit(1...Metrics.composerLines)
                            .focused($typing)
                            .padding(.leading, Space.medium)
                            .padding(.vertical, Space.small)
                            .frame(minHeight: inputHeight)
                            .accessibilityIdentifier("composer")
                        if ready {
                            Button(action: send) {
                                Image(systemName: "arrow.up")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.white)
                                    // As high as the line less the inset above and below: the same room on 3 sides.
                                    .frame(width: inputHeight - 2 * sendInset, height: inputHeight - 2 * sendInset)
                                    .background(Color("Brand"), in: .circle)
                            }
                            .buttonStyle(.plain)
                            // Named before the inset, so its frame is the circle's (ComposerTests reads it).
                            .accessibilityLabel("傳送")
                            .accessibilityIdentifier("send")
                            .padding(sendInset)
                            .tapTarget(Space.tight)
                            .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .padding(.trailing, ready ? 0 : Space.medium)
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("input")
                #if DEBUG
                // The capsule's own edge for ComposerTests: the send button's touch area reaches past it, so the
                // frame of "input" is larger than what is drawn. Debug builds only; the release has no such element.
                .background {
                    Color.clear.accessibilityElement().accessibilityIdentifier("capsule-edge")
                }
                #endif
                .glassEffect(.regular.interactive(),
                             in: .rect(cornerRadius: inputHeight / 2, style: .continuous))
                .animation(.snappy, value: ready)
            }
        }
        // Level with the header's round buttons, as in Messages.
        .padding(.horizontal, Space.large)
        .padding(.top, Space.small)
        .padding(.bottom, Space.small)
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
            Avatar(person: channel.peer, size: size)
        } else {
            Image(systemName: channel.winlab == true ? "megaphone.fill" : channel.kind == "private" ? "lock.fill" : "number")
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Color("Brand").gradient, in: .circle)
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
                Text(topic).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: Metrics.bubbleText)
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
        .clipShape(.rect(cornerRadius: Corner.bubble, style: .continuous))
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
