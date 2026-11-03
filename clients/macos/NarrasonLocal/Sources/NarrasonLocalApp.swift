import AppKit
import SwiftUI

@main
@MainActor
struct NarrasonLocalApp {
    static func main() {
        if CommandLine.arguments.contains("--run-log-self-test") {
            do { try LocalRunLogSync.selfTest(); exit(0) } catch { print("Shared log self-test failed: \((error as NSError).code)"); exit(1) }
        }
        if let status = LocalCredentialCommand.runIfRequested() { exit(status) }
        let app = NSApplication.shared
        if CommandLine.arguments.contains("--embedded-engine-self-test") || CommandLine.arguments.contains("--embedded-engine-live-test") {
            Task { await EmbeddedEngineCheck.run() }
            app.run()
            return
        }
        let delegate = LocalMacAppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class LocalMacAppDelegate: NSObject, NSApplicationDelegate {
    private let model = LocalMacModel()
    private var window: NSWindow?
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private lazy var lifecycle = AppLifecycle(
        isDirty: { [weak self] in self?.hasUnsavedSettings ?? false },
        isBusy: { [weak self] in self?.settingsBusy ?? false },
        save: { [weak self] in await self?.saveSettings() ?? false },
        discard: { [weak self] in self?.discardSettings() },
        present: { [weak self] intent, completion in self?.prompt(intent, completion: completion) },
        schedule: { work in DispatchQueue.main.async { work() } },
        commit: { [weak self] intent in try self?.commit(intent) },
        reportError: { [weak self] in self?.model.message = $0.localizedDescription })

    private var hasUnsavedSettings: Bool {
        if model.developerDirty { return true }
        return model.readers.isDirty
    }
    private var settingsBusy: Bool {
        if model.developerBusy { return true }
        return model.readers.isBusy
    }
    private func saveSettings() async -> Bool {
        if model.developerDirty {
            guard !model.readers.isDirty else {
                model.message = "请先分别保存人物页与开发者页草稿，再退出或重启。"
                return false
            }
            guard let save = model.saveDeveloper else { return false }
            return await save()
        }
        let saved = await model.readers.save()
        if saved { await model.publishSharedConfiguration() }
        return saved
    }
    private func discardSettings() {
        model.readers.discardChanges()
        model.discardDeveloper?()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        model.presentLibrary = { [weak self] in self?.showWindow() }
        model.lifecycle = { [weak self] in self?.window?.makeFirstResponder(nil); self?.lifecycle.request($0) }
        let menu = NSMenu()
        let appMenu = NSMenu(title: "Narrason Local")
        let settings = appMenu.addItem(withTitle: "设置项…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 Narrason Local", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let item = NSMenuItem(); item.submenu = appMenu; menu.addItem(item)
        let edit = NSMenu(title: "编辑")
        for (title, selector, key) in [("撤销", "undo:", "z"), ("重做", "redo:", "Z"), ("剪切", "cut:", "x"), ("复制", "copy:", "c"), ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: Selector(selector), keyEquivalent: key)
        }
        let editItem = NSMenuItem(); editItem.submenu = edit; menu.addItem(editItem)
        NSApp.mainMenu = menu
        configureMenuBar()
        // An intent may launch the app in the background; present UI only on user action.
    }

    private func configureMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem = item
        if let button = item.button {
            if let url = Bundle.main.url(forResource: "NarrasonMenuBarTemplate", withExtension: "png"),
               let image = NSImage(contentsOf: url) {
                image.size = NSSize(width: 18, height: 18)
                image.isTemplate = true
                button.image = image
            }
            button.imagePosition = .imageOnly
            button.toolTip = "Narrason Local"
            button.target = self
            button.action = #selector(toggleMenuBarPopover)
        }
        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 320, height: 244)
        let host = NSHostingController(rootView: LocalMenuBarContent(model: model,
            openApplication: { [weak self] in self?.model.section = .library; self?.showWindow() },
            saveForLater: { [weak self] in
                guard let self else { return }
                guard let text = NSPasteboard.general.string(forType: .string) else {
                    throw NSError(domain: "NarrasonLocalControl", code: 1,
                        userInfo: [NSLocalizedDescriptionKey: "剪贴板中没有可保存的文字。"])
                }
                try self.model.saveForLaterFromControl(text)
            }))
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
    }

    @objc private func toggleMenuBarPopover() {
        if popover.isShown { popover.performClose(nil); return }
        guard let button = statusItem?.button else { return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    private func showWindow() {
        popover.performClose(nil)
        if window == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1060, height: 780),
                styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            window.title = "Narrason Local"
            window.contentMinSize = NSSize(width: 800, height: 580)
            window.isReleasedWhenClosed = false
            window.setFrameAutosaveName("NarrasonLocalApplication")
            window.contentViewController = NSHostingController(rootView: LocalMacRootView(model: model))
            window.center(); self.window = window
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    func narrateClipboardFromControl() async throws {
        showWindow()
        guard let input = NSPasteboard.general.string(forType: .string),
              !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw NSError(domain: "NarrasonLocalControl", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "剪贴板中没有可朗读的文字。"])
        }
        model.stopNarration()
        // Let the cancelled request unwind before starting the replacement.
        await model.waitForNarrationToStop()
        model.narrateText(input)
    }

    func saveClipboardForLaterFromControl() throws {
        guard let input = NSPasteboard.general.string(forType: .string),
              !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw NSError(domain: "NarrasonLocalControl", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "剪贴板中没有可保存的文字。"])
        }
        try model.saveForLaterFromControl(input)
        showWindow()
    }

    @objc private func openSettings() { model.section = .settings; showWindow() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { showWindow(); return true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if lifecycle.permitsTermination { return .terminateNow }
        window?.makeFirstResponder(nil)
        lifecycle.request(.quit)
        return .terminateCancel
    }
    func applicationWillTerminate(_ notification: Notification) { model.stopNarration() }

    private func prompt(_ intent: AppLifecycle.Intent, completion: @escaping @MainActor (AppLifecycle.Choice) -> Void) {
        showWindow()
        let alert = NSAlert()
        alert.messageText = "保存设置修改后再\(intent == .restart ? "重启" : "退出")？"
        alert.informativeText = "修改只保存到 Narrason Local 的独立副本。"
        alert.addButton(withTitle: "保存"); alert.addButton(withTitle: "不保存"); alert.addButton(withTitle: "取消")
        guard let window else { completion(.cancel); return }
        alert.beginSheetModal(for: window) { response in
            completion(response == .alertFirstButtonReturn ? .save : response == .alertSecondButtonReturn ? .discard : .cancel)
        }
    }
    private func commit(_ intent: AppLifecycle.Intent) throws {
        if intent == .restart {
            let relaunch = Process()
            relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
            relaunch.arguments = ["-c", "for attempt in $(seq 1 150); do if ! kill -0 \"$1\" 2>/dev/null; then exec /usr/bin/open \"$2\"; fi; sleep 0.2; done", "narrason-local-relaunch", String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundleURL.path]
            try relaunch.run()
        }
        NSApp.terminate(nil)
    }
}
