import Foundation

/// A chat message's Markdown, read the way the portal website reads it (`message` mode in the portal's
/// components/markdown.tsx). A message is typed in a hurry, so only the Markdown nobody types by accident
/// counts: `code`, fenced code, **bold**, ~~strike~~, lists, > quotes, links and tables. Everything else stays
/// as typed: a leading #, a line of ---, 4 leading spaces, <tags>, one * or _ around a word, __init__, a
/// single ~. Every line break shows where it was typed.
///
/// Built from zyx-tw/app's ZyxKit Markdown parser, with the website's message rules.
enum MessageMarkdown {
    enum Block: Equatable {
        case paragraph(String)
        /// A list item: its marker ("•" or "3."), how deep it is nested, its words.
        case item(marker: String, depth: Int, text: String)
        case code(String)
        /// The quoted Markdown, drawn as blocks of its own.
        case quote(String)
        case table(header: [String], rows: [[String]])
    }

    private enum Open { case none, paragraph, item, quote, table }

    static func blocks(_ text: String) -> [Block] {
        var blocks: [Block] = []
        var paragraph: [String] = []
        var fence: (mark: Character, count: Int, lines: [String])?
        var table: (header: [String], rows: [[String]])?
        var open = Open.none
        /// A blank line came after the last block.
        var blank = false

        func flush() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))) }
            if let table { blocks.append(.table(header: table.header, rows: table.rows)) }
            paragraph = []
            table = nil
        }

        for raw in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = String(raw)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let indent = columns(line)

            if let open = fence {
                let marks = trimmed.prefix { $0 == open.mark }.count
                if marks >= open.count, trimmed.dropFirst(marks).allSatisfy(\.isWhitespace) {
                    blocks.append(.code(open.lines.joined(separator: "\n")))
                    fence = nil
                } else {
                    fence!.lines.append(line)
                }
                continue
            }
            if trimmed.isEmpty {
                flush()
                if open != .item { open = .none }
                blank = true
                continue
            }
            defer { blank = false }

            if indent < 4, let mark = trimmed.first, mark == "`" || mark == "~" {
                let count = trimmed.prefix { $0 == mark }.count
                // A ``` fence's info string has no backtick.
                if count >= 3, mark == "~" || !trimmed.dropFirst(count).contains("`") {
                    flush()
                    fence = (mark, count, [])
                    open = .none
                    continue
                }
            }
            if open == .table, table != nil {
                if trimmed.contains("|") {
                    table!.rows.append(fit(cells(trimmed), to: table!.header.count))
                    continue
                }
                flush()
                open = .none
            }
            if indent < 4, trimmed.hasPrefix(">") {
                flush()
                var words = trimmed.dropFirst()
                if words.first == " " { words = words.dropFirst() }
                if open == .quote, !blank, case .quote(let before)? = blocks.last {
                    blocks[blocks.count - 1] = .quote(before + "\n" + words)
                } else {
                    blocks.append(.quote(String(words)))
                }
                open = .quote
                continue
            }
            if let item = item(line),
               open != .paragraph || (!item.text.isEmpty && (item.number == nil || item.number == 1)) {
                flush()
                let depth = min(indent / 2, 3)
                var marker = "•"
                if let number = item.number {
                    marker = "\(next(after: blocks, depth: depth) ?? number)."
                }
                blocks.append(.item(marker: marker, depth: depth, text: item.text))
                open = .item
                continue
            }
            if open == .paragraph, let header = paragraph.last, header.contains("|"), delimiter(trimmed),
               cells(header).count == cells(trimmed).count {
                paragraph.removeLast()
                flush()
                table = (cells(header), [])
                open = .table
                continue
            }
            if open == .item, !blank || indent >= 2, case .item(let marker, let depth, let before)? = blocks.last {
                // A line under an item carries the item on: right under it, or indented after a blank line.
                blocks[blocks.count - 1] = .item(marker: marker, depth: depth, text: before + "\n" + trimmed)
                continue
            }
            if open == .quote, !blank, case .quote(let before)? = blocks.last {
                blocks[blocks.count - 1] = .quote(before + "\n" + trimmed)
                continue
            }
            if open != .paragraph { flush() }
            paragraph.append(trimmed)
            open = .paragraph
        }
        if let fence { blocks.append(.code(fence.lines.joined(separator: "\n"))) }
        flush()
        return blocks
    }

    /// The number after the ordered item before this one in the same list, as the website counts: `1. 1. 5.` reads 1, 2, 3.
    private static func next(after blocks: [Block], depth: Int) -> Int? {
        for block in blocks.reversed() {
            guard case .item(let marker, let other, _) = block else { return nil }
            if other > depth { continue }
            guard other == depth, marker != "•", let number = Int(marker.dropLast()) else { return nil }
            return number + 1
        }
        return nil
    }

    private static func columns(_ line: String) -> Int {
        line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
    }

    private static func item(_ line: String) -> (number: Int?, text: String)? {
        guard columns(line) < 8 else { return nil }
        let rest = line.drop { $0 == " " || $0 == "\t" }
        if let first = rest.first, "-*+".contains(first), rest.count == 1 || rest.dropFirst().first?.isWhitespace == true {
            return (nil, rest.dropFirst().trimmingCharacters(in: .whitespaces))
        }
        let digits = rest.prefix { $0.isASCII && $0.isNumber }
        let after = rest.dropFirst(digits.count)
        guard (1...9).contains(digits.count), let mark = after.first, mark == "." || mark == ")",
              after.count == 1 || after.dropFirst().first?.isWhitespace == true else { return nil }
        return (Int(digits), after.dropFirst().trimmingCharacters(in: .whitespaces))
    }

    /// The cells of a table row: split at each `|` not escaped and not inside `code`, outer pipes dropped.
    private static func cells(_ row: String) -> [String] {
        var cells: [String] = [], cell = "", code = false, escaped = false
        for char in row {
            if escaped { cell.append(char); escaped = false; continue }
            if char == "\\" { escaped = true; cell.append(char); continue }
            if char == "`" { code.toggle() }
            if char == "|", !code { cells.append(cell); cell = ""; continue }
            cell.append(char)
        }
        cells.append(cell)
        if row.hasPrefix("|") { cells.removeFirst() }
        if row.hasSuffix("|"), !row.hasSuffix("\\|"), cells.count > 0 { cells.removeLast() }
        return cells.map {
            $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\\|", with: "|")
        }
    }

    private static func fit(_ cells: [String], to count: Int) -> [String] {
        cells.count >= count ? Array(cells.prefix(count)) : cells + Array(repeating: "", count: count - cells.count)
    }

    /// The line of dashes under a table's header: `| --- | :-: |`.
    private static func delimiter(_ line: String) -> Bool {
        let parts = cells(line)
        return !parts.isEmpty && parts.allSatisfy { cell in
            let dashes = cell.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
            return !dashes.isEmpty && dashes.allSatisfy { $0 == "-" }
        }
    }

    // MARK: Inline

    /// The inline marks of one block: `code`, **bold**, ~~strike~~ and links, with every other mark as typed, and
    /// bare web and mail addresses made links. Links keep only http, https and mailto; a path on the portal
    /// (`/wiki/x`) opens on `base`. A picture is a link to it, as on the website.
    static func inline(_ words: String, base: URL? = nil) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard var rich = try? AttributedString(markdown: escaped(words), options: options) else {
            return AttributedString(words)
        }
        for run in rich.runs {
            guard let url = run.link else { continue }
            rich[run.range].link = safe(url, base: base)
        }
        return rich
    }

    /// The words with every mark the website keeps as typed escaped, so Apple's parser leaves it: one * or _, __two__,
    /// a single ~ and <. Code spans and escapes the writer typed stay as they are.
    static func escaped(_ words: String) -> String {
        let chars = Array(words)
        let bare = addresses(words)
        var out = "", i = 0
        func run(_ at: Int) -> Int {
            var end = at
            while end < chars.count, chars[end] == chars[at] { end += 1 }
            return end - at
        }
        while i < chars.count {
            let char = chars[i]
            if let (end, text) = bare[i] {
                // An address as typed: as a link's own address it stays, anywhere else it becomes <address>.
                let destination = i >= 2 && chars[i - 2] == "]" && chars[i - 1] == "("
                if destination || i >= 1 && chars[i - 1] == "<" {
                    out += String(chars[i..<end])
                } else if text.lowercased().hasPrefix("www.") {
                    // Shown as typed, opened over http as the website does.
                    out += "[" + text.replacingOccurrences(of: "_", with: "\\_") + "](<http://\(text)>)"
                } else {
                    out += "<\(text)>"
                }
                i = end
                continue
            }
            switch char {
            case "\\" where i + 1 < chars.count && chars[i + 1].isASCII && chars[i + 1].isPunctuation
                || i + 1 < chars.count && chars[i + 1].isASCII && chars[i + 1].isSymbol:
                out.append(char)
                out.append(chars[i + 1])
                i += 2
            case "`":
                let count = run(i)
                var close = i + count
                var found: Int?
                while close < chars.count {
                    if chars[close] == "`" {
                        let length = run(close)
                        if length == count { found = close; break }
                        close += length
                    } else {
                        close += 1
                    }
                }
                let end = found.map { $0 + count } ?? i + count
                // An unclosed run of backticks is plain text.
                out += found == nil ? String(repeating: "\\`", count: count) : String(chars[i..<end])
                i = end
            case "*", "~":
                let count = run(i)
                // Only a pair (**bold**, ~~strike~~) is a mark; an odd one out stays as typed.
                if count % 2 == 1 { out += "\\\(char)" }
                out += String(repeating: char, count: count - count % 2)
                i += count
            case "_", "<":
                out += "\\\(char)"
                i += 1
            case "!" where i + 1 < chars.count && chars[i + 1] == "[":
                // ![alt](url) reads as a link; its own text, or 圖片 with none.
                if i + 2 < chars.count, chars[i + 2] == "]" {
                    out += "[圖片"
                    i += 2
                } else {
                    i += 1
                }
            default:
                out.append(char)
                i += 1
            }
        }
        return out
    }

    private static func safe(_ url: URL, base: URL?) -> URL? {
        let text = url.absoluteString
        if let scheme = url.scheme?.lowercased() {
            return ["http", "https", "mailto"].contains(scheme) ? url : nil
        }
        guard text.hasPrefix("/"), !text.hasPrefix("//"), let base else { return nil }
        return URL(string: text, relativeTo: base)?.absoluteURL
    }

    /// Chinese puts no space after an address, so a bare link ends at the first full-width punctuation mark.
    private static let cjkStop = CharacterSet(charactersIn: "，。、；：！？）」』】〉》…")
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    /// The web and mail addresses in the words, by the character they start at: where each ends and its text.
    private static func addresses(_ words: String) -> [Int: (Int, String)] {
        guard let detector, words.contains(where: { $0 == "." || $0 == "@" }) else { return [:] }
        var found: [Int: (Int, String)] = [:]
        for match in detector.matches(in: words, range: NSRange(words.startIndex..., in: words)) {
            guard let range = Range(match.range, in: words) else { continue }
            var text = words[range]
            if let stop = text.unicodeScalars.firstIndex(where: { cjkStop.contains($0) }) { text = text[..<stop] }
            let lower = text.lowercased()
            let mail = match.url?.scheme?.lowercased() == "mailto" && text.contains("@")
            // As GFM links them: an address that starts with http://, https:// or www., or a mail address. A file name
            // such as main.rs stays text.
            guard !text.isEmpty, mail || lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("www."),
                  !text.contains(where: { "<> ".contains($0) })
            else { continue }
            let start = words.distance(from: words.startIndex, to: range.lowerBound)
            found[start] = (start + text.count, String(text))
        }
        return found
    }
}
