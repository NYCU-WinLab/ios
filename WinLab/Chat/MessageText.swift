import SwiftUI
import ZyxUI

/// A message's words as the portal website shows them: lists, quotes, code and tables as blocks; `code`, **bold**,
/// ~~strike~~ and links inside each; every other mark as typed (MessageMarkdown). As wide as its words, up to the
/// bubble. The look follows zyx-tw/app's MarkdownText, set closer as the website sets a message.
struct MessageText: View {
    let text: String
    @Environment(Portal.self) private var portal: Portal?

    var body: some View {
        let blocks = MessageMarkdown.blocks(text)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                view(block)
                    .padding(.top, index == 0 ? 0 : Self.gap(blocks[index - 1], block))
            }
        }
        .lineSpacing(MessageSpacing.lineSpacing)
        .textSelection(.enabled)
    }

    /// Items of one list sit closer than blocks (MessageSpacing).
    private static func gap(_ before: MessageMarkdown.Block, _ block: MessageMarkdown.Block) -> CGFloat {
        if case .item = before, case .item = block { return MessageSpacing.itemGap }
        return MessageSpacing.blockGap
    }

    @ViewBuilder private func view(_ block: MessageMarkdown.Block) -> some View {
        switch block {
        case .paragraph(let words):
            Text(inline(words))
        case .item(let marker, let depth, let words):
            HStack(alignment: .firstTextBaseline, spacing: MessageSpacing.markerGap) {
                Text(marker)
                    .monospacedDigit()
                    .fontWeight(marker == "•" ? .heavy : .regular)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: MessageSpacing.marker, alignment: .trailing)
                Text(inline(words))
            }
            .padding(.leading, CGFloat(depth) * MessageSpacing.nest)
        case .code(let code):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.callout.monospaced())
                    .padding(.horizontal, Space.medium)
                    .padding(.vertical, Space.small)
            }
            .background(.fill.tertiary, in: .rect(cornerRadius: Corner.inner))
        case .quote(let words):
            MessageText(text: words)
                .foregroundStyle(.secondary)
                .padding(.leading, Space.medium)
                .overlay(alignment: .leading) {
                    Capsule().fill(.separator).frame(width: Metrics.quoteBar)
                }
        case .table(let header, let rows):
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .leading, horizontalSpacing: Space.large, verticalSpacing: Space.small) {
                    GridRow {
                        ForEach(Array(header.enumerated()), id: \.offset) { _, cell in
                            Text(inline(cell)).fontWeight(.medium).foregroundStyle(.secondary)
                        }
                    }
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, cells in
                        Divider()
                        GridRow {
                            ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                                Text(inline(cell))
                            }
                        }
                    }
                }
                .font(.callout)
            }
        }
    }

    /// Inline code in the code face on a light fill, as on the website; links underlined.
    private func inline(_ words: String) -> AttributedString {
        var rich = MessageMarkdown.inline(words, base: portal?.base)
        for run in rich.runs {
            if run.inlinePresentationIntent?.contains(.code) == true {
                rich[run.range].font = .body.monospaced()
                rich[run.range].backgroundColor = Color.primary.opacity(0.08)
            }
            if run.link != nil {
                rich[run.range].underlineStyle = .single
            }
        }
        return rich
    }
}

#Preview {
    ScrollView {
        VStack(alignment: .leading, spacing: Space.large) {
            Bubble(side: .theirs) {
                MessageText(text: """
                測試 702：部署完成，請看 `portal.winlab.tw/changelog`。
                改了 3 個地方：
                - `lib/chat.ts` 的 **send** 流程
                - 新增 `release-notes/feat-chat-markdown.md`
                - 只有測試帳號看得到

                設定：
                ```json
                {"channel": "test-702", "notify": "none", "items": [1, 2, 3], "note": "a long line"}
                ```
                1. 第一步
                2. 第二步

                > 引用一句話

                | 項目 | 狀態 |
                | --- | --- |
                | chat | 好了 |
                """)
            }
            Bubble(side: .mine) {
                MessageText(text: """
                測試 702 亂打的符號：2*3*4 = 24，__init__ 與 snake_case，約 ~5 分到 ~10 分
                按 <Enter> 送出，vector<int> 也照打
                這行下面是破折號
                ---
                # 不是標題
                2026. 年度計畫
                    開頭 4 個空白
                + 加號開頭
                """)
            }
        }
        .padding()
    }
}
