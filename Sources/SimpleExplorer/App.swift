import AppKit
import QuickLookUI
import SwiftUI

@main
enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.delegate = AppDelegate.shared
        app.setActivationPolicy(.regular)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static let shared = AppDelegate()
    private(set) var windows: [WindowController] = []

    func applicationWillFinishLaunching(_ n: Notification) { NSApp.mainMenu = MainMenu.make() }

    func applicationDidFinishLaunching(_ n: Notification) {
        if windows.isEmpty { newWindow(Places.home) }
        NSApp.activate()
    }

    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows visible: Bool) -> Bool {
        if windows.isEmpty { newWindow(Places.home) }
        return true
    }

    /// `open -a "Simple Explorer" pasta`, largar uma pasta no ícone do Dock, L("Open with").
    func application(_ app: NSApplication, open urls: [URL]) {
        for url in urls where url.isFileURL {
            let folder = FileItem(url: url).isFolder ? url : url.deletingLastPathComponent()
            if let c = (NSApp.keyWindow?.windowController as? WindowController) ?? windows.last {
                c.tabs.open(folder)
                c.window?.makeKeyAndOrderFront(nil)
            } else { newWindow(folder) }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { false }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    func newWindow(_ url: URL) {
        let c = WindowController(url: url)
        windows.append(c)
        c.showWindow(nil)
        c.window?.makeKeyAndOrderFront(nil)
    }

    func closed(_ c: WindowController) { windows.removeAll { $0 === c } }

    func closeTab(_ b: Browser, in tabs: Tabs) {
        if !tabs.close(b) { windows.first { $0.tabs === tabs }?.window?.close() }
    }

    /// Corre o mesmo script do repositório, incluído na app.
    @objc func addFinderAction(_ sender: Any?) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [Bundle.main.path(forResource: "install-finder-action", ofType: "sh") ?? ""]
        do {
            try p.run()
            p.waitUntilExit()
            guard p.terminationStatus == 0 else { throw OpError(message: "exit \(p.terminationStatus)") }
            let alert = NSAlert()
            alert.messageText = L("“Open with VS Code” was added to Finder")
            alert.informativeText = L("Right-click a file or folder in Finder and choose Quick Actions.")
            alert.runModal()
        } catch { Actions.fail(L("Couldn’t add the Finder action"), error.localizedDescription) }
    }

    @objc func newWindow(_ sender: Any?) {
        newWindow((NSApp.keyWindow?.windowController as? WindowController)?.tabs.current.url ?? Places.home)
    }
}

/// Os comandos dos menus chegam aqui pela responder chain; campos de texto respondem primeiro a ⌘C/⌘V/⌘X.
@MainActor
final class WindowController: NSWindowController, NSWindowDelegate, NSMenuItemValidation {
    let tabs: Tabs
    private var browser: Browser { tabs.current }

    init(url: URL) {
        tabs = Tabs(url: url)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 680),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Simple Explorer"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.contentView = NSHostingView(rootView: RootView(tabs: tabs))
        window.setContentSize(NSSize(width: 1080, height: 680))
        super.init(window: window)
        window.delegate = self
        window.center()
        let others = AppDelegate.shared.windows
        if others.isEmpty { window.setFrameAutosaveName("main") }
        else if let last = others.last?.window {
            window.setFrame(last.frame.offsetBy(dx: 24, dy: -24), display: false)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    func windowWillClose(_ n: Notification) { AppDelegate.shared.closed(self) }

    @objc func newTab(_ s: Any?) { tabs.open(Places.home) }
    @objc func closeTab(_ s: Any?) { AppDelegate.shared.closeTab(browser, in: tabs) }
    @objc func nextTab(_ s: Any?) { tabs.cycle(1) }
    @objc func previousTab(_ s: Any?) { tabs.cycle(-1) }
    @objc func newFolder(_ s: Any?) { Actions.create(folder: true, in: browser) }
    @objc func openSelection(_ s: Any?) { Actions.open(browser) }
    @objc func openVSCode(_ s: Any?) {
        let urls = browser.selectedItems.map(\.url)
        Actions.openInVSCode(urls.isEmpty ? [browser.url] : urls)
    }
    @objc func renameItem(_ s: Any?) { browser.renameRequest = browser.selection.first }
    @objc func trashItems(_ s: Any?) { Actions.trash(browser) }
    @objc func properties(_ s: Any?) {
        let urls = browser.selectedItems.map(\.url)
        Actions.showProperties(urls.isEmpty ? [browser.url] : urls)
    }
    @objc func copy(_ s: Any?) { Actions.copy(browser, cut: false) }
    @objc func cut(_ s: Any?) { Actions.copy(browser, cut: true) }
    @objc func paste(_ s: Any?) { Actions.paste(browser) }
    @objc func copyPath(_ s: Any?) {
        let urls = browser.selectedItems.map(\.url)
        Actions.copyPaths(urls.isEmpty ? [browser.url] : urls)
    }
    @objc func performUndo(_ s: Any?) {
        if let text = window?.firstResponder as? NSTextView { text.undoManager?.undo() } else { Actions.undo(browser) }
    }
    @objc func editAddress(_ s: Any?) { browser.editingAddress = true }
    @objc func focusSearch(_ s: Any?) { NotificationCenter.default.post(name: .focusSearch, object: browser) }
    @objc func refresh(_ s: Any?) { browser.reload() }
    @objc func back(_ s: Any?) { browser.goBack() }
    @objc func forward(_ s: Any?) { browser.goForward() }
    @objc func up(_ s: Any?) { browser.goUp() }
    @objc func goHome(_ s: Any?) { browser.navigate(to: Places.home) }
    @objc func showDetails(_ s: Any?) { browser.viewMode = .details }
    @objc func showIcons(_ s: Any?) { browser.viewMode = .icons }
    @objc func toggleHidden(_ s: Any?) { Places.shared.showHidden.toggle() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let count = browser.selection.count
        switch item.action {
        case #selector(copy(_:)), #selector(cut(_:)), #selector(trashItems), #selector(openSelection): return count > 0
        case #selector(renameItem): return count == 1
        case #selector(paste(_:)): return Actions.canPaste
        case #selector(performUndo): return window?.firstResponder is NSTextView || Actions.canUndo
        case #selector(back): return !browser.backStack.isEmpty
        case #selector(forward): return !browser.forwardStack.isEmpty
        case #selector(up): return browser.canGoUp
        case #selector(showDetails): item.state = browser.viewMode == .details ? .on : .off
        case #selector(showIcons): item.state = browser.viewMode == .icons ? .on : .off
        case #selector(toggleHidden): item.state = Places.shared.showHidden ? .on : .off
        default: break
        }
        return true
    }

    // MARK: Quick Look (barra de espaço)

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) { panel.dataSource = self }
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) { panel.dataSource = nil }
}

extension WindowController: @preconcurrency QLPreviewPanelDataSource {
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { tabs.current.selection.count }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        let items = tabs.current.selectedItems
        return items.indices.contains(index) ? items[index].url as NSURL : nil
    }
}

@MainActor
enum MainMenu {
    static func make() -> NSMenu {
        typealias W = WindowController
        let bar = NSMenu()
        func key(_ k: Int) -> String { String(UnicodeScalar(k)!) }

        let finder = item(L("Add “Open with VS Code” to Finder"), #selector(AppDelegate.addFinderAction))
        finder.target = AppDelegate.shared
        add(bar, "Simple Explorer", [
            item(L("About Simple Explorer"), #selector(NSApplication.orderFrontStandardAboutPanel(_:))), .separator(),
            finder, .separator(),
            item(L("Hide Simple Explorer"), #selector(NSApplication.hide(_:)), "h"),
            item(L("Hide Others"), #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]), .separator(),
            item(L("Quit Simple Explorer"), #selector(NSApplication.terminate(_:)), "q"),
        ])
        let newWindow = item(L("New window"), #selector(AppDelegate.newWindow(_:) as (AppDelegate) -> (Any?) -> Void), "n")
        newWindow.target = AppDelegate.shared
        add(bar, L("File"), [
            newWindow,
            item(L("New tab"), #selector(W.newTab), "t"),
            item(L("New folder"), #selector(W.newFolder), "n", [.command, .shift]), .separator(),
            item(L("Open"), #selector(W.openSelection), "o"),
            item(L("Open with VS Code"), #selector(W.openVSCode), "e", [.command, .shift]),
            item(L("Rename"), #selector(W.renameItem)),
            item(L("Delete"), #selector(W.trashItems)),
            item(L("Properties"), #selector(W.properties), "i"), .separator(),
            item(L("Close tab"), #selector(W.closeTab), "w"),
            item(L("Close window"), #selector(NSWindow.performClose(_:)), "w", [.command, .shift]),
        ])
        add(bar, L("Edit"), [
            item(L("Undo"), #selector(W.performUndo), "z"), .separator(),
            item(L("Cut"), #selector(NSText.cut(_:)), "x"),
            item(L("Copy"), #selector(NSText.copy(_:)), "c"),
            item(L("Paste"), #selector(NSText.paste(_:)), "v"),
            item(L("Copy as path"), #selector(W.copyPath), "c", [.command, .shift]),
            item(L("Select all"), #selector(NSText.selectAll(_:)), "a"), .separator(),
            item(L("Search"), #selector(W.focusSearch), "f"),
        ])
        add(bar, L("View"), [
            item(L("Details"), #selector(W.showDetails), "1"),
            item(L("Large icons"), #selector(W.showIcons), "2"),
            item(L("Hidden items"), #selector(W.toggleHidden), ".", [.command, .shift]), .separator(),
            item(L("Refresh"), #selector(W.refresh), key(NSF5FunctionKey), []),
        ])
        add(bar, L("Go"), [
            item(L("Back"), #selector(W.back), "["),
            item(L("Forward"), #selector(W.forward), "]"),
            item(L("Up one level"), #selector(W.up)),
            item(L("Home folder"), #selector(W.goHome), "h", [.command, .shift]),
            item(L("Edit address"), #selector(W.editAddress), "l"),
        ])
        NSApp.windowsMenu = add(bar, L("Window"), [
            item(L("Minimize"), #selector(NSWindow.performMiniaturize(_:)), "m"),
            item(L("Zoom"), #selector(NSWindow.performZoom(_:))), .separator(),
            item(L("Next tab"), #selector(W.nextTab), "\t", .control),
            item(L("Previous tab"), #selector(W.previousTab), "\t", [.control, .shift]),
        ])
        return bar
    }

    private static func item(_ title: String, _ action: Selector, _ key: String = "",
                             _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.keyEquivalentModifierMask = mods
        return i
    }

    @discardableResult
    private static func add(_ bar: NSMenu, _ title: String, _ items: [NSMenuItem]) -> NSMenu {
        let menu = NSMenu(title: title)
        items.forEach(menu.addItem)
        let holder = NSMenuItem()
        holder.submenu = menu
        bar.addItem(holder)
        return menu
    }
}
