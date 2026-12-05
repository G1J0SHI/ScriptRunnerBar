import AppKit
import ScriptRunnerBarCore

/// The menu bar icon: click shows the window; right-click (or Control-click)
/// opens a menu that also runs scripts.
@MainActor
final class StatusItemController: NSObject {
    private static let recentLimit = 5

    private let model: AppModel
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var observation: Task<Void, Never>?

    init(model: AppModel) {
        self.model = model
        super.init()
        statusItem.button?.target = self
        statusItem.button?.action = #selector(clicked)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem.button?.imagePosition = .imageLeading
        observeStatus()
    }

    isolated deinit {
        observation?.cancel()
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        let wantsMenu = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        if wantsMenu { showMenu() } else { SystemActions.showMainWindow() }
        model.unseenFailure = nil
    }

    /// Attached only for this click; a permanent menu would also take the left click.
    private func showMenu() {
        statusItem.menu = makeMenu()
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let open = item("Open ScriptRunnerBar", #selector(openWindow))
        if model.isGlobalHotKeyEnabled {
            open.keyEquivalent = "r"
            open.keyEquivalentModifierMask = [.control, .option, .command]
        }
        menu.addItem(open)
        let quickRun = item("Quick Run\u{2026}", #selector(openQuickRun))
        if model.isGlobalHotKeyEnabled {
            quickRun.keyEquivalent = "p"
            quickRun.keyEquivalentModifierMask = [.control, .option, .command]
        }
        menu.addItem(quickRun)
        if let id = model.unseenFailure, let tab = model.tabs.first(where: { $0.id == id }) {
            let failed = item("\(tab.title) failed: Show Output", #selector(showFailedTab(_:)))
            failed.representedObject = id
            failed.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "Failed")
            menu.addItem(failed)
        }
        if let last = model.lastRunScript {
            let again = scriptItem(last)
            again.title = model.isRunning(last) ? "Stop \(last.displayName)" : "Run Again: \(last.displayName)"
            menu.addItem(again)
        }

        addScripts(model.favoriteScripts, titled: ScriptSection.favoritesTitle, to: menu)
        addChains(to: menu)
        addScripts(model.recentScripts(limit: Self.recentLimit), titled: "Recent", to: menu)

        menu.addItem(.separator())
        menu.addItem(allScriptsItem())
        menu.addItem(item(AppAction.openToolbox.title, #selector(openToolbox)))
        let stop = item(AppAction.stopAll.title, #selector(stopAll))
        stop.isEnabled = AppAction.stopAll.isEnabled(in: model)
        menu.addItem(stop)
        menu.addItem(.separator())
        menu.addItem(item("About ScriptRunnerBar", #selector(about)))
        menu.addItem(item("Settings\u{2026}", #selector(settings), key: ","))
        menu.addItem(.separator())
        menu.addItem(item("Quit ScriptRunnerBar", #selector(NSApplication.terminate(_:)), key: "q", target: NSApp))
        return menu
    }

    private func addChains(to menu: NSMenu) {
        guard !model.chains.isEmpty else { return }
        let parent = NSMenuItem(title: "Chains", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        for chain in model.chains {
            let entry = item(chain.name, #selector(runChain(_:)))
            entry.representedObject = chain.name
            entry.isEnabled = model.runningChain == nil
            submenu.addItem(entry)
        }
        parent.submenu = submenu
        menu.addItem(.separator())
        menu.addItem(parent)
    }

    @objc private func runChain(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, let chain = model.chains.first(where: { $0.name == name }) else { return }
        model.runChain(chain)
    }

    private func addScripts(_ scripts: [Script], titled title: String, to menu: NSMenu) {
        guard !scripts.isEmpty else { return }
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: title))
        scripts.forEach { menu.addItem(scriptItem($0)) }
    }

    private func allScriptsItem() -> NSMenuItem {
        let parent = NSMenuItem(title: "All Scripts", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        for section in ScriptSection.sections(of: model.scripts) {
            if let title = section.displayTitle {
                if submenu.numberOfItems > 0 { submenu.addItem(.separator()) }
                submenu.addItem(.sectionHeader(title: title))
            }
            section.scripts.forEach { submenu.addItem(scriptItem($0)) }
        }
        parent.submenu = submenu
        parent.isEnabled = !model.scripts.isEmpty
        return parent
    }

    /// The icon says how the last run went (running, passed, failed or stopped), so a glance at the menu is enough.
    private func scriptItem(_ script: Script) -> NSMenuItem {
        let menuItem = item(script.displayName, #selector(toggleScript(_:)))
        menuItem.representedObject = script.id
        let last = model.lastRun(of: script)
        if model.isRunning(script) {
            menuItem.image = NSImage(systemSymbolName: "stop.fill", accessibilityDescription: "Running, click to stop")
        } else if let last {
            let tint = NSImage.SymbolConfiguration(paletteColors: [NSColor(last.outcome.color)])
            menuItem.image = NSImage(systemSymbolName: last.outcome.symbol, accessibilityDescription: last.outcome.statusDescription)?
                .withSymbolConfiguration(tint)
        } else {
            menuItem.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: "Run")
        }
        menuItem.toolTip = [script.subtitle, last?.summary()].compactMap(\.self).joined(separator: "\n")
        menuItem.isEnabled = script.isExecutable
        return menuItem
    }

    private func item(_ title: String, _ action: Selector, key: String = "", target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target ?? self
        return item
    }

    @objc private func openWindow() { SystemActions.showMainWindow() }
    @objc private func openQuickRun() { model.summonQuickRun() }

    @objc private func showFailedTab(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? OutputTab.ID { model.showTab(id: id) }
    }

    @objc private func openToolbox() { model.browseToolbox() }
    @objc private func stopAll() { AppAction.stopAll.perform(in: model) }

    @objc private func toggleScript(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? Script.ID, let script = model.script(id: id) else { return }
        model.toggleRun(script)
    }

    @objc private func about() { SystemActions.showAbout() }
    @objc private func settings() { SystemActions.showSettings() }

    private func observeStatus() {
        let model = model
        observation = Task { [weak self] in
            let statuses = Observations { (count: model.runningCount, failed: model.unseenFailure != nil) }
            for await status in statuses {
                self?.updateIcon(count: status.count, failed: status.failed)
            }
        }
    }

    private func updateIcon(count: Int, failed: Bool) {
        var label = count > 0 ? "ScriptRunnerBar, \(count) running" : "ScriptRunnerBar"
        if failed { label += ", a run failed" }
        let symbol = failed ? "exclamationmark.triangle.fill" : (count > 0 ? "terminal.fill" : "terminal")
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        image?.isTemplate = true
        statusItem.button?.image = image
        // One running is shown by the filled icon; a number only helps beyond that.
        statusItem.button?.title = count > 1 ? "\(count)" : ""
        statusItem.button?.toolTip = label
    }
}
