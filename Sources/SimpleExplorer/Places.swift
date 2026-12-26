import AppKit

/// Estado partilhado por todas as janelas: pastas afixadas, mais usadas, discos e preferências.
@MainActor
final class Places: ObservableObject {
    static let shared = Places()

    struct Volume: Identifiable {
        let url: URL, name: String, free: Int64, total: Int64
        var id: URL { url }
    }

    @Published private(set) var pinned: [URL]
    @Published private var visits: [String: Double]
    @Published private(set) var volumes: [Volume] = []
    @Published var showHidden: Bool { didSet { defaults.set(showHidden, forKey: "showHidden") } }

    private let defaults: UserDefaults
    static let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: false)

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        showHidden = defaults.bool(forKey: "showHidden")
        visits = defaults.dictionary(forKey: "visits") as? [String: Double] ?? [:]
        let standard = ["Desktop", "Downloads", "Documents", "Pictures", "Music", "Movies"]
            .map { Self.home.appendingPathComponent($0, isDirectory: false).path }
        pinned = (defaults.stringArray(forKey: "pinned") ?? standard).map { URL(fileURLWithPath: $0, isDirectory: false) }
        refreshVolumes()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshVolumes() }
            }
        }
    }

    /// As cinco pastas mais visitadas que ainda não estão noutro sítio da barra lateral.
    var frequent: [URL] {
        let excluded = Set(pinned.map(\.path) + ["/", Self.home.path] + volumes.map(\.url.path))
        return visits.filter { !excluded.contains($0.key) && $0.value >= 1.5 }
            .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .lazy.filter { FileManager.default.fileExists(atPath: $0.key) }
            .prefix(5).map { URL(fileURLWithPath: $0.key, isDirectory: false) }
    }

    func recordVisit(_ url: URL) {
        // Decaimento: hábitos antigos dão lugar aos recentes.
        var v = visits.mapValues { $0 * 0.99 }.filter { $0.value > 0.05 }
        v[url.path, default: 0] += 1
        visits = v
        defaults.set(v, forKey: "visits")
    }

    func forget(_ url: URL) {
        visits[url.path] = nil
        defaults.set(visits, forKey: "visits")
    }

    func isPinned(_ url: URL) -> Bool { pinned.contains { $0.path == url.path } }

    func togglePin(_ url: URL) {
        if isPinned(url) { pinned.removeAll { $0.path == url.path } }
        else { pinned.append(URL(fileURLWithPath: url.path, isDirectory: false)) }
        savePins()
    }

    func movePin(from: IndexSet, to: Int) {
        pinned.move(fromOffsets: from, toOffset: to)
        savePins()
    }

    private func savePins() { defaults.set(pinned.map(\.path), forKey: "pinned") }

    func refreshVolumes() {
        let keys: Set<URLResourceKey> = [.volumeNameKey, .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeTotalCapacityKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: .skipHiddenVolumes) ?? []
        volumes = urls.map { url in
            let v = try? url.resourceValues(forKeys: keys)
            let important = v?.volumeAvailableCapacityForImportantUsage ?? 0
            return Volume(url: URL(fileURLWithPath: url.path, isDirectory: false), name: v?.volumeName ?? url.lastPathComponent,
                          free: important > 0 ? important : Int64(v?.volumeAvailableCapacity ?? 0),
                          total: Int64(v?.volumeTotalCapacity ?? 0))
        }
    }

    /// Nome a mostrar, com as pastas do sistema traduzidas ("Transferências", …).
    static func displayName(_ url: URL) -> String {
        if url.path == "/" {
            return shared.volumes.first { $0.url.path == "/" }?.name ?? "Macintosh HD"
        }
        return FileManager.default.displayName(atPath: url.path)
    }

    static func symbol(_ url: URL) -> String {
        guard url.deletingLastPathComponent().path == home.path else { return url.path == home.path ? "house.fill" : "folder.fill" }
        switch url.lastPathComponent {
        case "Desktop": return "menubar.dock.rectangle"
        case "Downloads": return "arrow.down.to.line"
        case "Documents": return "doc.text.fill"
        case "Pictures": return "photo.fill"
        case "Music": return "music.note"
        case "Movies": return "film.fill"
        default: return "folder.fill"
        }
    }
}
