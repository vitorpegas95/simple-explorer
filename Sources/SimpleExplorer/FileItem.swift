import AppKit

struct FileItem: Identifiable, Equatable, Sendable {
    let url: URL
    let name: String
    /// Pasta navegável. Um pacote (.app, etc.) conta como ficheiro; um symlink para pasta conta como pasta.
    let isFolder: Bool
    let modified: Date?
    let size: Int64?
    let kind: String

    var id: URL { url }

    static let keys: [URLResourceKey] = [
        .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey,
        .contentModificationDateKey, .fileSizeKey, .localizedTypeDescriptionKey,
    ]

    init(url: URL) {
        let values = try? url.resourceValues(forKeys: Set(Self.keys))
        var folder = (values?.isDirectory ?? false) && !(values?.isPackage ?? false)
        if values?.isSymbolicLink == true {
            let target = try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            folder = (target?.isDirectory ?? false) && !(target?.isPackage ?? false)
        }
        // URL sem barra final, para que a igualdade não dependa da origem do URL.
        self.url = URL(fileURLWithPath: url.path, isDirectory: false)
        name = url.lastPathComponent
        isFolder = folder
        modified = values?.contentModificationDate
        size = (values?.isDirectory ?? false) ? nil : values?.fileSize.map(Int64.init)
        kind = folder ? L("File folder") : (values?.localizedTypeDescription ?? L("File"))
    }
}

enum SortKey: String, CaseIterable {
    case name, modified, kind, size

    var title: String {
        switch self {
        case .name: L("Name")
        case .modified: L("Date modified")
        case .kind: L("Type")
        case .size: L("Size")
        }
    }
}

enum Listing {
    static func contents(of folder: URL, showHidden: Bool) throws -> [FileItem] {
        try FileManager.default.contentsOfDirectory(
            at: folder.resolvingSymlinksInPath(),
            includingPropertiesForKeys: FileItem.keys,
            options: showHidden ? [] : [.skipsHiddenFiles]
        ).map { FileItem(url: folder.appendingPathComponent($0.lastPathComponent, isDirectory: false)) }
    }

    static let searchLimit = 2000

    /// Pesquisa recursiva por nome. Verifica cancelamento para que escrever depressa não acumule pesquisas.
    static func search(_ text: String, in folder: URL, showHidden: Bool) -> [FileItem] {
        guard let walker = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: [.isPackageKey],
            options: showHidden ? [.skipsPackageDescendants] : [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { _, _ in true }
        ) else { return [] }
        var found: [FileItem] = []
        while let url = walker.nextObject() as? URL {
            if Task.isCancelled || found.count >= searchLimit { break }
            if url.lastPathComponent.localizedStandardContains(text) { found.append(FileItem(url: url)) }
        }
        return found
    }

    /// Pastas primeiro, sempre, como no Windows.
    static func sorted(_ items: [FileItem], by key: SortKey, ascending: Bool) -> [FileItem] {
        items.sorted { a, b in
            if a.isFolder != b.isFolder { return a.isFolder }
            let order: ComparisonResult
            switch key {
            case .name: order = .orderedSame
            case .modified: order = (a.modified ?? .distantPast).compare(b.modified ?? .distantPast)
            case .kind: order = a.kind.localizedStandardCompare(b.kind)
            case .size:
                let x = a.size ?? -1, y = b.size ?? -1
                order = x == y ? .orderedSame : (x < y ? .orderedAscending : .orderedDescending)
            }
            if order != .orderedSame { return (order == .orderedAscending) == ascending }
            let byName = a.name.localizedStandardCompare(b.name)
            if byName == .orderedSame { return a.url.path < b.url.path }
            return (byName == .orderedAscending) == (key == .name ? ascending : true)
        }
    }
}

enum Format {
    private static let date: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        return f
    }()
    static func date(_ d: Date?) -> String { d.map(date.string(from:)) ?? "" }
    static func size(_ s: Int64?) -> String { s.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "" }
}
