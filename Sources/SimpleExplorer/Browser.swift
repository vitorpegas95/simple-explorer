import AppKit
import Combine

extension URL {
    /// Forma canónica usada em toda a app: sem barra final.
    var plain: URL { URL(fileURLWithPath: path, isDirectory: false) }
}

enum ViewMode: String { case details, icons }

/// Estado de um separador.
@MainActor
final class Browser: ObservableObject, Identifiable {
    let id = UUID()
    @Published private(set) var url: URL
    @Published private(set) var items: [FileItem] = []
    @Published private(set) var generation = 0
    @Published var selection: Set<URL> = []
    @Published private(set) var searchText = ""
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var sortKey: SortKey
    @Published private(set) var ascending: Bool
    @Published var viewMode: ViewMode { didSet { UserDefaults.standard.set(viewMode.rawValue, forKey: "viewMode") } }
    /// Item a pôr em modo de edição de nome assim que aparecer na vista.
    @Published var renameRequest: URL?
    @Published var editingAddress = false
    @Published private(set) var backStack: [URL] = []
    @Published private(set) var forwardStack: [URL] = []

    /// A tabela ou grelha visível, para devolver o foco do teclado.
    weak var contentView: NSView?

    private var raw: [FileItem] = []
    private var loadTask: Task<Void, Never>?
    private var watcher: DispatchSourceFileSystemObject?
    private var pendingReload: DispatchWorkItem?
    private var hiddenObserver: AnyCancellable?

    init(url: URL) {
        self.url = url.plain
        let d = UserDefaults.standard
        sortKey = SortKey(rawValue: d.string(forKey: "sortKey") ?? "") ?? .name
        ascending = d.object(forKey: "ascending") as? Bool ?? true
        viewMode = ViewMode(rawValue: d.string(forKey: "viewMode") ?? "") ?? .details
        hiddenObserver = Places.shared.$showHidden.dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.reload() }
        load(keepSelection: false)
        watch()
    }

    deinit {
        loadTask?.cancel()
        watcher?.cancel()
    }

    var title: String { Places.displayName(url) }
    var selectedItems: [FileItem] { items.filter { selection.contains($0.url) } }
    var isSearching: Bool { !searchText.isEmpty }
    var canGoUp: Bool { url.path != "/" }

    // MARK: Navegação

    func navigate(to target: URL, select: URL? = nil) {
        let target = target.plain
        if target != url {
            backStack.append(url)
            forwardStack = []
            go(to: target, select: select)
            Places.shared.recordVisit(target)
        } else {
            searchText = ""
            if let select { selection = [select.plain] }
            load(keepSelection: true)
        }
    }

    private func go(to target: URL, select: URL?) {
        url = target
        searchText = ""
        editingAddress = false
        renameRequest = nil
        selection = select.map { [$0.plain] } ?? []
        load(keepSelection: select != nil)
        watch()
    }

    func goBack() {
        guard let target = backStack.popLast() else { return }
        let from = url
        forwardStack.append(from)
        go(to: target, select: from)
    }

    func goForward() {
        guard let target = forwardStack.popLast() else { return }
        backStack.append(url)
        go(to: target, select: nil)
    }

    func goUp() {
        guard canGoUp else { return }
        navigate(to: url.deletingLastPathComponent(), select: url)
    }

    func focusContent() {
        DispatchQueue.main.async { [weak self] in
            guard let view = self?.contentView else { return }
            view.window?.makeFirstResponder(view)
        }
    }

    // MARK: Conteúdo

    func reload() { load(keepSelection: true) }

    func setSearch(_ text: String) {
        guard text != searchText else { return }
        searchText = text
        load(keepSelection: false, delay: text.isEmpty ? 0 : 250)
    }

    func setSort(_ key: SortKey, ascending: Bool) {
        guard key != sortKey || ascending != self.ascending else { return }
        sortKey = key
        self.ascending = ascending
        UserDefaults.standard.set(key.rawValue, forKey: "sortKey")
        UserDefaults.standard.set(ascending, forKey: "ascending")
        apply(raw)
    }

    private func apply(_ new: [FileItem]) {
        raw = new
        let sorted = Listing.sorted(new, by: sortKey, ascending: ascending)
        guard sorted != items else { return }
        items = sorted
        generation += 1
    }

    private func load(keepSelection: Bool, delay: Int = 0) {
        loadTask?.cancel()
        let folder = url, text = searchText, hidden = Places.shared.showHidden
        isLoading = true
        loadTask = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
            if Task.isCancelled { return }
            let work = Task.detached(priority: .userInitiated) { () -> Result<[FileItem], Error> in
                text.isEmpty ? Result { try Listing.contents(of: folder, showHidden: hidden) }
                    : .success(Listing.search(text, in: folder, showHidden: hidden))
            }
            let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard let self, !Task.isCancelled else { return }
            self.isLoading = false
            switch result {
            case let .success(found):
                self.errorMessage = nil
                self.apply(found)
                let present = Set(found.map(\.url))
                self.selection = keepSelection ? self.selection.intersection(present) : []
            case let .failure(error):
                self.errorMessage = error.localizedDescription
                self.apply([])
                self.selection = []
            }
        }
    }

    /// Atualiza sozinho quando a pasta muda no disco.
    private func watch() {
        watcher?.cancel()
        watcher = nil
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .delete, .rename], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pendingReload?.cancel()
                let item = DispatchWorkItem { [weak self] in
                    MainActor.assumeIsolated { if self?.isSearching == false { self?.reload() } }
                }
                self.pendingReload = item
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: item)
            }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        watcher = source
    }

    /// Seleciona itens acabados de criar, opcionalmente a editar o nome.
    func reveal(_ urls: [URL], rename: Bool = false) {
        selection = Set(urls.map(\.plain))
        if rename { renameRequest = urls.first?.plain }
        load(keepSelection: true)
    }
}

/// Separadores de uma janela.
@MainActor
final class Tabs: ObservableObject {
    @Published private(set) var all: [Browser]
    @Published private(set) var current: Browser

    init(url: URL) {
        let b = Browser(url: url)
        all = [b]
        current = b
    }

    func select(_ b: Browser) { current = b }

    func open(_ url: URL) {
        let b = Browser(url: url)
        let i = all.firstIndex { $0 === current } ?? all.count - 1
        all.insert(b, at: i + 1)
        current = b
    }

    /// Devolve false se era o último separador.
    func close(_ b: Browser) -> Bool {
        guard all.count > 1, let i = all.firstIndex(where: { $0 === b }) else { return false }
        all.remove(at: i)
        if current === b { current = all[min(i, all.count - 1)] }
        return true
    }

    func cycle(_ step: Int) {
        guard let i = all.firstIndex(where: { $0 === current }) else { return }
        current = all[(i + step + all.count) % all.count]
    }
}
