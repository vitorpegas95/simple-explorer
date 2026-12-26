import AppKit
import QuickLookThumbnailing
import QuickLookUI
import SwiftUI

// MARK: - Partilhado entre lista e grelha

/// Etiqueta que se transforma em campo de texto para mudar o nome.
final class NameField: NSTextField, NSTextFieldDelegate {
    private var onEnd: ((String?) -> Void)?
    private var original = ""

    func beginRename(isFolder: Bool, onEnd: @escaping (String?) -> Void) {
        original = stringValue
        self.onEnd = onEnd
        delegate = self
        isEditable = true
        isSelectable = true
        drawsBackground = true
        backgroundColor = .textBackgroundColor
        guard window?.makeFirstResponder(self) == true, let editor = currentEditor() else { return finish(nil) }
        let base = isFolder ? original : (original as NSString).deletingPathExtension
        editor.selectedRange = NSRange(location: 0, length: (base as NSString).length)
    }

    private func finish(_ name: String?) {
        guard let end = onEnd else { return }
        onEnd = nil
        isEditable = false
        isSelectable = false
        drawsBackground = false
        if name == nil { stringValue = original }
        end(name)
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        let name = stringValue
        // Sai do ciclo do field editor antes de mexer na vista.
        DispatchQueue.main.async { self.finish(name) }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(cancelOperation(_:)) else { return false }
        abortEditing()
        finish(nil)
        return true
    }
}

@MainActor
enum Keys {
    /// Atalhos ao estilo do Windows, só com o foco na lista de ficheiros.
    static func handle(_ event: NSEvent, _ b: Browser) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .shift, .control])
        switch (event.specialKey, flags) {
        case (.carriageReturn, []), (.enter, []), (.downArrow, .command): Actions.open(b)
        case (.f2, []): b.renameRequest = b.selection.count == 1 ? b.selection.first : nil
        case (.deleteForward, []), (.delete, .command), (.backspace, .command): Actions.trash(b)
        case (.delete, []), (.backspace, []), (.leftArrow, .option): b.goBack()
        case (.rightArrow, .option): b.goForward()
        case (.upArrow, .option), (.upArrow, .command): b.goUp()
        default:
            guard event.charactersIgnoringModifiers == " ", flags.isEmpty else { return false }
            togglePreview()
        }
        return true
    }

    static func togglePreview() {
        guard let panel = QLPreviewPanel.shared() else { return }
        panel.isVisible ? panel.orderOut(nil) : panel.makeKeyAndOrderFront(nil)
    }
}

@MainActor
enum Drop {
    /// Regra do Windows: move no mesmo disco, copia entre discos; Option força a cópia.
    static func operation(_ info: NSDraggingInfo, to folder: URL) -> NSDragOperation {
        let urls = Actions.fileURLs(info.draggingPasteboard)
        guard !urls.isEmpty else { return [] }
        if urls.contains(where: { FileOps.samePath($0, folder) || FileOps.isInside(folder, $0) }) { return [] }
        let mask = info.draggingSourceOperationMask
        let copyForced = NSEvent.modifierFlags.contains(.option)
        if !copyForced, urls.allSatisfy({ FileOps.samePath($0.deletingLastPathComponent(), folder) }) { return [] }
        if !copyForced, mask.contains(.move), urls.allSatisfy({ sameVolume($0, folder) }) { return .move }
        return mask.contains(.copy) ? .copy : []
    }

    static func perform(_ info: NSDraggingInfo, to folder: URL, in b: Browser) -> Bool {
        let op = operation(info, to: folder)
        guard op != [] else { return false }
        Actions.transfer(Actions.fileURLs(info.draggingPasteboard), to: folder, move: op == .move, in: b)
        return true
    }

    private static func sameVolume(_ a: URL, _ b: URL) -> Bool {
        func id(_ u: URL) -> NSObject? { (try? u.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? NSObject }
        guard let x = id(a), let y = id(b) else { return false }
        return x.isEqual(y)
    }
}

@MainActor
private func itemOpacity(_ item: FileItem) -> CGFloat {
    Actions.isCut(item.url) || item.name.hasPrefix(".") ? 0.5 : 1
}

// MARK: - Lista (Detalhes)

final class ExplorerTable: NSTableView {
    weak var browser: Browser?

    override func keyDown(with event: NSEvent) {
        if let browser, Keys.handle(event, browser) { return }
        super.keyDown(with: event)
    }

    private var fitted: (width: CGFloat, columns: Int) = (0, 0)

    /// Ajusta a coluna do nome para que todas caibam. Só atua quando muda a largura disponível ou o
    /// número de colunas visíveis, para respeitar os ajustes feitos à mão.
    func fitColumns() {
        guard let clip = enclosingScrollView?.contentView.bounds.width, clip > 0,
              let name = tableColumn(withIdentifier: .init("name")) else { return }
        let visible = tableColumns.filter { !$0.isHidden }
        guard fitted != (clip, visible.count) else { return }
        fitted = (clip, visible.count)
        let used = visible.reduce(0) { $0 + $1.width + intercellSpacing.width }
        name.width = max(160, name.width + clip - used)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let browser else { return nil }
        window?.makeFirstResponder(self)
        let row = row(at: convert(event.locationInWindow, from: nil))
        if row < 0 { deselectAll(nil) }
        else if !selectedRowIndexes.contains(row) { selectRowIndexes([row], byExtendingSelection: false) }
        return ContextMenu.make(for: browser)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { browser?.focusContent() }
    }
}

extension NSTableView {
    func reloadVisible() {
        reloadData(forRowIndexes: IndexSet(integersIn: Range(rows(in: visibleRect)) ?? 0..<0),
                   columnIndexes: IndexSet(integersIn: 0..<numberOfColumns))
    }
}

struct FileListView: NSViewRepresentable {
    @ObservedObject var browser: Browser

    func makeCoordinator() -> Coordinator { Coordinator(browser) }

    func makeNSView(context: Context) -> NSScrollView {
        let table = ExplorerTable()
        let c = context.coordinator
        table.browser = browser
        for (id, title, width) in [("name", L("Name"), 220.0), ("location", L("Location"), 220), ("modified", L("Date modified"), 140),
                                   ("kind", L("Type"), 170), ("size", L("Size"), 90)] {
            let col = NSTableColumn(identifier: .init(id))
            col.title = title
            col.width = width
            col.minWidth = 60
            if id != "location" { col.sortDescriptorPrototype = NSSortDescriptor(key: id, ascending: true) }
            if id == "size" { col.headerCell.alignment = .right }
            table.addTableColumn(col)
        }
        table.style = .fullWidth
        table.rowHeight = 28
        table.allowsMultipleSelection = true
        table.columnAutoresizingStyle = .noColumnAutoresizing
        table.backgroundColor = .clear
        table.autosaveName = "detailsColumns"
        table.autosaveTableColumns = true
        table.dataSource = c
        table.delegate = c
        table.target = c
        table.doubleAction = #selector(Coordinator.doubleClick)
        table.registerForDraggedTypes([.fileURL])
        table.setDraggingSourceOperationMask([.copy, .move, .link], forLocal: false)
        table.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        c.table = table
        browser.contentView = table
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(c, selector: #selector(Coordinator.resized),
                                               name: NSView.frameDidChangeNotification, object: scroll.contentView)
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        return scroll
    }

    func updateNSView(_ view: NSScrollView, context: Context) { context.coordinator.update() }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        let browser: Browser
        weak var table: ExplorerTable?
        private var items: [FileItem] = []
        private var generation = -1
        private var syncing = false
        private var renaming = false

        init(_ b: Browser) { browser = b }

        func update() {
            guard let table, !renaming else { return }
            syncing = true
            defer { syncing = false }
            table.tableColumn(withIdentifier: .init("location"))?.isHidden = !browser.isSearching
            table.fitColumns()
            let sort = table.sortDescriptors.first
            if sort?.key != browser.sortKey.rawValue || sort?.ascending != browser.ascending {
                table.sortDescriptors = [NSSortDescriptor(key: browser.sortKey.rawValue, ascending: browser.ascending)]
            }
            if generation != browser.generation {
                generation = browser.generation
                items = browser.items
                table.reloadData()
            }
            let rows = IndexSet(items.indices.filter { browser.selection.contains(items[$0].url) })
            if rows != table.selectedRowIndexes {
                table.selectRowIndexes(rows, byExtendingSelection: false)
                if let first = rows.first { table.scrollRowToVisible(first) }
            }
            if let url = browser.renameRequest, let row = items.firstIndex(where: { $0.url == url }) {
                DispatchQueue.main.async { self.beginRename(row, url) }
            }
        }

        private func beginRename(_ row: Int, _ url: URL) {
            guard let table, browser.renameRequest == url, items.indices.contains(row), items[row].url == url else { return }
            browser.renameRequest = nil
            table.scrollRowToVisible(row)
            guard let cell = table.view(atColumn: table.column(withIdentifier: .init("name")), row: row, makeIfNecessary: true) as? NSTableCellView,
                  let field = cell.textField as? NameField else { return }
            renaming = true
            field.beginRename(isFolder: items[row].isFolder) { [weak self] name in
                guard let self else { return }
                self.renaming = false
                if let name { Actions.rename(url, to: name, in: self.browser) }
                self.update()
                self.browser.focusContent()
            }
        }

        @objc func resized() { table?.fitColumns() }

        @objc func doubleClick() {
            if let table, table.clickedRow >= 0 { Actions.open(browser) }
        }

        func numberOfRows(in tableView: NSTableView) -> Int { items.count }

        func tableView(_ t: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
            guard let column, items.indices.contains(row) else { return nil }
            let item = items[row]
            let isName = column.identifier.rawValue == "name"
            let cell = t.makeView(withIdentifier: column.identifier, owner: nil) as? NSTableCellView ?? makeCell(column.identifier, isName)
            cell.textField?.stringValue = switch column.identifier.rawValue {
            case "name": item.name
            case "location": item.url.deletingLastPathComponent().path
            case "modified": Format.date(item.modified)
            case "kind": item.kind
            default: Format.size(item.size)
            }
            cell.imageView?.image = isName ? NSWorkspace.shared.icon(forFile: item.url.path) : nil
            cell.toolTip = isName ? item.url.path : nil
            cell.alphaValue = itemOpacity(item)
            return cell
        }

        private func makeCell(_ id: NSUserInterfaceItemIdentifier, _ isName: Bool) -> NSTableCellView {
            let cell = NSTableCellView()
            cell.identifier = id
            let text = isName ? NameField(labelWithString: "") : NSTextField(labelWithString: "")
            text.lineBreakMode = .byTruncatingMiddle
            text.translatesAutoresizingMaskIntoConstraints = false
            text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            if !isName { text.textColor = .secondaryLabelColor }
            if id.rawValue == "size" { text.alignment = .right }
            cell.addSubview(text)
            cell.textField = text
            var leading = text.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2)
            if isName {
                let image = NSImageView()
                image.translatesAutoresizingMaskIntoConstraints = false
                cell.addSubview(image)
                cell.imageView = image
                leading = text.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 7)
                NSLayoutConstraint.activate([
                    image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                    image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                    image.widthAnchor.constraint(equalToConstant: 18), image.heightAnchor.constraint(equalToConstant: 18),
                ])
            }
            NSLayoutConstraint.activate([
                leading,
                text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
            return cell
        }

        func tableViewSelectionDidChange(_ n: Notification) {
            guard !syncing, let table else { return }
            browser.selection = Set(table.selectedRowIndexes.filter(items.indices.contains).map { items[$0].url })
            Preview.refresh()
        }

        func tableView(_ t: NSTableView, sortDescriptorsDidChange old: [NSSortDescriptor]) {
            guard !syncing, let s = t.sortDescriptors.first, let key = s.key.flatMap(SortKey.init) else { return }
            browser.setSort(key, ascending: s.ascending)
        }

        func tableView(_ t: NSTableView, typeSelectStringFor column: NSTableColumn?, row: Int) -> String? {
            column?.identifier.rawValue == "name" ? items[row].name : nil
        }

        func tableView(_ t: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? { items[row].url as NSURL }

        func tableView(_ t: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                       proposedDropOperation op: NSTableView.DropOperation) -> NSDragOperation {
            if op == .on, items.indices.contains(row), items[row].isFolder {
                return Drop.operation(info, to: items[row].url)
            }
            t.setDropRow(-1, dropOperation: .on)
            return Drop.operation(info, to: browser.url)
        }

        func tableView(_ t: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
            Drop.perform(info, to: items.indices.contains(row) ? items[row].url : browser.url, in: browser)
        }
    }
}

// MARK: - Grelha (Ícones grandes)

final class ExplorerGrid: NSCollectionView {
    weak var browser: Browser?

    override func keyDown(with event: NSEvent) {
        if let browser, Keys.handle(event, browser) { return }
        super.keyDown(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if event.clickCount == 2, let browser, indexPathForItem(at: convert(event.locationInWindow, from: nil)) != nil {
            Actions.open(browser)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let browser else { return nil }
        window?.makeFirstResponder(self)
        let path = indexPathForItem(at: convert(event.locationInWindow, from: nil))
        if path == nil || !selectionIndexPaths.contains(path!) {
            selectionIndexPaths = path.map { [$0] } ?? []
            (delegate as? FileGridView.Coordinator)?.pushSelection()
        }
        return ContextMenu.make(for: browser)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { browser?.focusContent() }
    }
}

extension NSCollectionView {
    func reloadVisible() {
        for case let cell as GridCell in visibleItems() { cell.refreshOpacity() }
    }
}

final class GridCell: NSCollectionViewItem {
    static let id = NSUserInterfaceItemIdentifier("cell")
    let name = NameField(wrappingLabelWithString: "")
    private let icon = NSImageView()
    private var item: FileItem?

    override func loadView() {
        view = NSView()
        view.wantsLayer = true
        view.layer?.cornerRadius = 6
        name.alignment = .center
        name.isSelectable = false
        name.maximumNumberOfLines = 2
        name.cell?.truncatesLastVisibleLine = true
        name.font = .systemFont(ofSize: 12)
        icon.imageScaling = .scaleProportionallyUpOrDown
        for v in [icon, name] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(v)
        }
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        NSLayoutConstraint.activate([
            icon.topAnchor.constraint(equalTo: view.topAnchor, constant: 6),
            icon.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            icon.widthAnchor.constraint(equalToConstant: 72), icon.heightAnchor.constraint(equalToConstant: 72),
            name.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 4),
            name.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
            name.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
            name.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor, constant: -2),
        ])
    }

    func show(_ item: FileItem) {
        self.item = item
        name.stringValue = item.name
        view.toolTip = item.url.path
        icon.image = NSWorkspace.shared.icon(forFile: item.url.path)
        refreshOpacity()
        guard !item.isFolder else { return }
        let request = QLThumbnailGenerator.Request(fileAt: item.url, size: CGSize(width: 72, height: 72), scale: 2, representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] rep, _ in
            guard let image = rep?.nsImage else { return }
            DispatchQueue.main.async { if self?.item?.url == item.url { self?.icon.image = image } }
        }
    }

    func refreshOpacity() { if let item { view.alphaValue = itemOpacity(item) } }

    override var isSelected: Bool { didSet { paint() } }
    override var highlightState: NSCollectionViewItem.HighlightState { didSet { paint() } }
    private func paint() {
        let on = isSelected || highlightState == .forSelection || highlightState == .asDropTarget
        view.layer?.backgroundColor = on ? NSColor.controlAccentColor.withAlphaComponent(0.3).cgColor : nil
    }
}

struct FileGridView: NSViewRepresentable {
    @ObservedObject var browser: Browser

    func makeCoordinator() -> Coordinator { Coordinator(browser) }

    func makeNSView(context: Context) -> NSScrollView {
        let grid = ExplorerGrid()
        let c = context.coordinator
        let layout = NSCollectionViewFlowLayout()
        layout.itemSize = NSSize(width: 112, height: 118)
        layout.minimumInteritemSpacing = 4
        layout.minimumLineSpacing = 6
        layout.sectionInset = NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
        grid.browser = browser
        grid.collectionViewLayout = layout
        grid.isSelectable = true
        grid.allowsMultipleSelection = true
        grid.backgroundColors = [.clear]
        grid.register(GridCell.self, forItemWithIdentifier: GridCell.id)
        grid.dataSource = c
        grid.delegate = c
        grid.registerForDraggedTypes([.fileURL])
        grid.setDraggingSourceOperationMask([.copy, .move, .link], forLocal: false)
        grid.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        c.grid = grid
        browser.contentView = grid
        let scroll = NSScrollView()
        scroll.documentView = grid
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        return scroll
    }

    func updateNSView(_ view: NSScrollView, context: Context) { context.coordinator.update() }

    @MainActor
    final class Coordinator: NSObject, NSCollectionViewDataSource, NSCollectionViewDelegate {
        let browser: Browser
        weak var grid: ExplorerGrid?
        private var items: [FileItem] = []
        private var generation = -1
        private var renaming = false

        init(_ b: Browser) { browser = b }

        func update() {
            guard let grid, !renaming else { return }
            if generation != browser.generation {
                generation = browser.generation
                items = browser.items
                grid.reloadData()
            }
            let paths = Set(items.indices.filter { browser.selection.contains(items[$0].url) }.map { IndexPath(item: $0, section: 0) })
            if paths != grid.selectionIndexPaths {
                grid.selectionIndexPaths = paths
                if let first = paths.min() { grid.scrollToItems(at: [first], scrollPosition: .nearestHorizontalEdge) }
            }
            if let url = browser.renameRequest, let i = items.firstIndex(where: { $0.url == url }) {
                DispatchQueue.main.async { self.beginRename(i, url) }
            }
        }

        private func beginRename(_ i: Int, _ url: URL) {
            guard let grid, browser.renameRequest == url, items.indices.contains(i), items[i].url == url else { return }
            browser.renameRequest = nil
            let path = IndexPath(item: i, section: 0)
            grid.scrollToItems(at: [path], scrollPosition: .nearestHorizontalEdge)
            grid.layoutSubtreeIfNeeded()
            guard let cell = grid.item(at: path) as? GridCell else { return }
            renaming = true
            cell.name.beginRename(isFolder: items[i].isFolder) { [weak self] name in
                guard let self else { return }
                self.renaming = false
                if let name { Actions.rename(url, to: name, in: self.browser) }
                self.update()
                self.browser.focusContent()
            }
        }

        func pushSelection() {
            guard let grid else { return }
            browser.selection = Set(grid.selectionIndexPaths.map(\.item).filter(items.indices.contains).map { items[$0].url })
            Preview.refresh()
        }

        func collectionView(_ v: NSCollectionView, numberOfItemsInSection section: Int) -> Int { items.count }
        func collectionView(_ v: NSCollectionView, itemForRepresentedObjectAt path: IndexPath) -> NSCollectionViewItem {
            let cell = v.makeItem(withIdentifier: GridCell.id, for: path) as! GridCell
            cell.show(items[path.item])
            return cell
        }
        func collectionView(_ v: NSCollectionView, didSelectItemsAt paths: Set<IndexPath>) { pushSelection() }
        func collectionView(_ v: NSCollectionView, didDeselectItemsAt paths: Set<IndexPath>) { pushSelection() }
        func collectionView(_ v: NSCollectionView, pasteboardWriterForItemAt path: IndexPath) -> NSPasteboardWriting? {
            items[path.item].url as NSURL
        }

        private func folder(at path: IndexPath, _ op: NSCollectionView.DropOperation) -> URL? {
            guard op == .on, items.indices.contains(path.item), items[path.item].isFolder else { return nil }
            return items[path.item].url
        }

        func collectionView(_ v: NSCollectionView, validateDrop info: NSDraggingInfo,
                            proposedIndexPath path: AutoreleasingUnsafeMutablePointer<NSIndexPath>,
                            dropOperation op: UnsafeMutablePointer<NSCollectionView.DropOperation>) -> NSDragOperation {
            // `.before` sobre uma pasta significa que o rato está em cima dela.
            if let hit = v.indexPathForItem(at: v.convert(info.draggingLocation, from: nil)), let target = folder(at: hit, .on) {
                path.pointee = hit as NSIndexPath
                op.pointee = .on
                return Drop.operation(info, to: target)
            }
            op.pointee = .before
            return Drop.operation(info, to: browser.url)
        }

        func collectionView(_ v: NSCollectionView, acceptDrop info: NSDraggingInfo, indexPath: IndexPath,
                            dropOperation op: NSCollectionView.DropOperation) -> Bool {
            Drop.perform(info, to: folder(at: indexPath, op) ?? browser.url, in: browser)
        }
    }
}

@MainActor
enum Preview {
    static func refresh() {
        if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible { QLPreviewPanel.shared().reloadData() }
    }
}
