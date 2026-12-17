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

    init(channel: Channel) { _model = State(initialValue: ConversationModel(channel: channel)) }

    var body: some View {
        ScrollViewReader { proxy in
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
                .padding(.horizontal, Space.large)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .onTapGesture { typing = false }
            .onChange(of: model.messages.last?.id) { _, _ in
                withAnimation(.snappy) { proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: model.pending.count) { _, _ in
                withAnimation(.snappy) { proxy.scrollTo("end", anchor: .bottom) }
            }
            .safeAreaInset(edge: .bottom) { composer }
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
                VStack(alignment: side == .mine ? .trailing : .leading, spacing: Space.tight) {
                    if side == .theirs && !model.channel.isDM && !joinsBefore {
                        Text(message.author?.display_name ?? "已離開的成員")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, Space.large)
                    }
                    bubble(message, side: side, run: Run(before: joinsBefore, after: joinsAfter))
                    if !message.reactions.isEmpty { reactions(message) }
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
                    Text(LocalizedStringKey(message.body.markdownSafe)).textSelection(.enabled)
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
                    if !item.body.isEmpty { Text(item.body) }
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
            HStack(alignment: .bottom, spacing: Space.small) {
                PhotosPicker(selection: $photos, maxSelectionCount: 10, matching: .images) {
                    Image(systemName: "plus")
                        .font(.title3)
                        .frame(width: Metrics.tap, height: Metrics.tap)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel("加照片")
                TextField("訊息", text: $draft, axis: .vertical)
                    .lineLimit(1...6)
                    .focused($typing)
                    .padding(.vertical, Space.small + Space.tight)
                    .frame(minHeight: Metrics.tap)
                    .accessibilityIdentifier("composer")
                Button {
                    send()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.title3.weight(.semibold))
                        .frame(width: Metrics.tap, height: Metrics.tap)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.circle)
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && images.isEmpty)
                .accessibilityLabel("傳送")
            }
        }
        .padding(Space.small)
        .glass(corner: 22 + Space.small)
        .padding(.horizontal, Space.medium)
        .padding(.bottom, Space.small)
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

extension String {
    /// A member's words shown as Markdown for links and emphasis, with what Markdown would eat kept as typed.
    var markdownSafe: String {
        replacingOccurrences(of: "\\", with: "\\\\")
    }
}
