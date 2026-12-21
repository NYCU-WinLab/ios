import QuickLook
import SwiftUI
import WinLabUI

// The parts of the portal's cloud actions the app shows (portal contract/actions.json).

struct CloudEntry: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let kind: String
    let size: Double
    let modified: Date
    /// find_files: where it is, and whose.
    let folder: String?
    let owner: String?

    var isFolder: Bool { kind == "folder" }
}

struct CloudFolder: Decodable {
    let entries: [CloudEntry]
}

struct ProjectList: Decodable {
    struct Project: Decodable, Identifiable, Hashable {
        let folder_id: String
        let name: String
        let archived: Bool
        var id: String { folder_id }
    }
    let projects: [Project]
}

struct Download: Decodable {
    let url: String
    let name: String
}

/// Cloud: the member's project folders and own files, search across both, and a file opened in Quick Look, whose
/// share button saves it to Files or sends it on.
struct CloudScreen: View {
    @Environment(Portal.self) private var portal
    @State private var projects: [ProjectList.Project] = []
    @State private var query = ""
    @State private var found: [CloudEntry]?

    var body: some View {
        NavigationStack {
            Group {
                if let found, !query.isEmpty {
                    List(found) { entry in EntryLink(entry: entry, detail: entry.folder) }
                        .overlay {
                            if found.isEmpty { ContentUnavailableView.search(text: query) }
                        }
                } else {
                    FolderList(folder: nil) {
                        if !projects.isEmpty {
                            Section("專案") {
                                ForEach(projects) { project in
                                    NavigationLink(value: Place(id: project.folder_id, name: project.name)) {
                                        Label(project.name, systemImage: "folder.badge.person.crop")
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .belowLargeTitle()
            .navigationTitle("雲端")
            .navigationDestination(for: Place.self) { place in
                FolderList(folder: place.id) { EmptyView() }.navigationTitle(place.name)
            }
            .searchable(text: $query, prompt: "搜尋檔案")
            .task(id: query) {
                guard !query.isEmpty else { found = nil; return }
                try? await Task.sleep(for: .milliseconds(300))
                found = try? await portal.run("find_files", ["query": query], as: CloudFolder.self).entries
            }
        }
        .task {
            projects = (try? await portal.run("list_projects", as: ProjectList.self).projects
                .filter { !$0.archived }) ?? []
        }
    }
}

/// A folder to open: its id and name, for the title.
struct Place: Hashable {
    let id: String
    let name: String
}

/// One folder's entries, folders first; top is whatever goes above them (the project folders at the top level).
struct FolderList<Top: View>: View {
    @Environment(Portal.self) private var portal
    let folder: String?
    @ViewBuilder let top: Top
    @State private var entries: [CloudEntry] = []
    @State private var failed: String?
    @State private var loaded = false

    var body: some View {
        List {
            top
            Section(folder == nil ? "我的檔案" : "") {
                ForEach(entries) { entry in EntryLink(entry: entry, detail: nil) }
            }
        }
        .belowLargeTitle()
        .overlay {
            if loaded && entries.isEmpty && folder != nil {
                ContentUnavailableView(failed ?? "沒有檔案", systemImage: "folder")
            }
        }
        .refreshable { await load() }
        .task { await load() }
    }

    private func load() async {
        do {
            let input: [String: Any] = folder.map { ["folder_id": $0] } ?? [:]
            entries = try await portal.run("list_files", input, as: CloudFolder.self).entries
            failed = nil
        } catch { failed = error.localizedDescription }
        loaded = true
    }
}

/// A folder opens in place; a file downloads and opens in Quick Look.
struct EntryLink: View {
    @Environment(Portal.self) private var portal
    let entry: CloudEntry
    let detail: String?
    @State private var preview: URL?
    @State private var loading = false
    @State private var failed: String?

    var body: some View {
        if entry.isFolder {
            NavigationLink(value: Place(id: entry.id, name: entry.name)) { row }
        } else {
            Button { open() } label: { row }
                .foregroundStyle(.primary)
                .quickLookPreview($preview)
                .alert(failed ?? "", isPresented: Binding(get: { failed != nil }, set: { _ in failed = nil })) {
                    Button("好") {}
                }
        }
    }

    private var row: some View {
        HStack(spacing: Space.medium) {
            Image(systemName: entry.isFolder ? "folder.fill" : Self.symbol(entry.name))
                .font(.title3)
                .foregroundStyle(entry.isFolder ? AnyShapeStyle(Color.brand) : AnyShapeStyle(.secondary))
                .frame(width: Control.icon)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.hairline) {
                Text(entry.name).lineLimit(1)
                Text(subtitle).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if loading { ProgressView() }
        }
    }

    private var subtitle: String {
        let when = entry.modified.formatted(.relative(presentation: .named))
        if let detail { return "\(detail)，\(when)" }
        if entry.isFolder { return when }
        return "\(Int64(entry.size).formatted(.byteCount(style: .file)))，\(when)"
    }

    private func open() {
        loading = true
        Task {
            defer { loading = false }
            do {
                let link = try await portal.run("get_file_download", ["id": entry.id], as: Download.self)
                guard let url = URL(string: link.url, relativeTo: portal.base)?.absoluteURL else { return }
                let (file, _) = try await URLSession.shared.download(from: url)
                let named = URL.temporaryDirectory.appending(path: entry.id).appending(path: link.name)
                try? FileManager.default.removeItem(at: named.deletingLastPathComponent())
                try FileManager.default.createDirectory(at: named.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: file, to: named)
                preview = named
            } catch let error as PortalError { failed = error.message }
            catch { failed = "下載失敗" }
        }
    }

    static func symbol(_ name: String) -> String {
        switch (name as NSString).pathExtension.lowercased() {
        case "pdf": "doc.richtext"
        case "png", "jpg", "jpeg", "heic", "webp", "gif": "photo"
        case "mp4", "mov", "m4v": "film"
        case "ppt", "pptx", "key": "rectangle.on.rectangle"
        case "xls", "xlsx", "csv", "numbers": "tablecells"
        case "zip", "gz", "tar": "doc.zipper"
        default: "doc"
        }
    }
}
