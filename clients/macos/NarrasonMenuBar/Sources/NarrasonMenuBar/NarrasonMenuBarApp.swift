import AppKit
import Combine
import NarrasonTerminalCore
import SwiftUI
#if canImport(WidgetKit)
import WidgetKit
#endif

/// AppKit owns the only application window and menus; SwiftUI supplies its native content.
@main
@MainActor
struct NarrasonMenuBarApp {
    static func main() {
        let application = NSApplication.shared
        let delegate = MenuBarAppDelegate()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}

@MainActor
final class MenuBarAppDelegate: NSObject, NSApplicationDelegate {
    let model = MenuBarModel()
    private lazy var navigation = NarrasonApplicationNavigation(model: model)
    private let popover = NSPopover()
    private var applicationWindow: NSWindow?
    private var statusItem: NSStatusItem?
    private var stateCancellable: AnyCancellable?

    private lazy var lifecycle = AppLifecycle(
        isDirty: { [weak self] in self?.navigation.readers.isDirty ?? false },
        isBusy: { [weak self] in self?.navigation.readers.isBusy ?? false },
        save: { [weak self] in await self?.navigation.readers.save() ?? false },
        discard: { [weak self] in self?.navigation.readers.discardChanges() },
        present: { [weak self] intent, completion in self?.presentLifecyclePrompt(intent, completion: completion) },
        commit: { [weak self] intent in try self?.commitLifecycle(intent) },
        reportError: { [weak self] error in self?.model.settingsMessage = "无法重启 App：\(error.localizedDescription)" }
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        configureMenus()
        #if canImport(WidgetKit)
        if #available(macOS 26.0, *) { ControlCenter.shared.reloadAllControls() }
        #endif
        model.requestAppLifecycle = { [weak self] intent in self?.lifecycle.request(intent) }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem = item
        if let button = item.button {
            button.image = Self.menuBarImage()
            button.imagePosition = .imageOnly
            button.toolTip = "Narrason · 左键打开 mini 播放器，右键打开主 App"
            button.target = self
            button.action = #selector(togglePopover)
            let secondaryClick = NSClickGestureRecognizer(target: self, action: #selector(openApplicationFromStatusItem))
            secondaryClick.buttonMask = 0x2
            button.addGestureRecognizer(secondaryClick)
        }

        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 320, height: 136)
        let playerHost = NSHostingController(rootView: MenuBarContent(model: model, openApplication: { [weak self] in self?.showApplication(.library) }))
        playerHost.sizingOptions = [.preferredContentSize]
        popover.contentViewController = playerHost

        stateCancellable = model.$serviceState.sink { [weak self] state in
            self?.statusItem?.button?.alphaValue = state.menuBarOpacity
        }

        DispatchQueue.main.async { [weak self] in self?.showPopover() }
    }

    func narrateClipboardFromControl() async throws {
        guard model.clientEnabled else {
            throw NarrasonTerminalError.service("请先在 Narrason 设置中开启客户端。")
        }
        guard let text = NSPasteboard.general.string(forType: .string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw NarrasonTerminalError.service("剪贴板中没有可朗读的文字。")
        }
        guard !model.isGenerating else {
            throw NarrasonTerminalError.service("已有讲述正在生成，请完成或停止后再试。")
        }
        showPopover()
        await model.refresh()
        model.narrateText(text)
    }

    func saveClipboardForLaterFromControl() throws {
        guard let text = NSPasteboard.general.string(forType: .string) else {
            throw NarrasonTerminalError.service("剪贴板中没有可保存的文字。")
        }
        model.savedForLaterID = try TerminalHistoryStore().saveForLater(text).id
        showApplication(.library)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if lifecycle.permitsTermination { return .terminateNow }
        applicationWindow?.makeFirstResponder(nil)
        lifecycle.request(.quit)
        // Cancel this synchronous attempt. The coordinator starts a fresh termination
        // only after the sheet has closed and the user has approved the draft action.
        return .terminateCancel
    }

    private func presentLifecyclePrompt(_ intent: AppLifecycle.Intent,
                                        completion: @escaping @MainActor (AppLifecycle.Choice) -> Void) {
        showApplication(navigation.section)
        guard let window = applicationWindow else { completion(.cancel); return }
        let alert = NSAlert()
        let action = intent == .restart ? "重启" : "退出"
        alert.messageText = "保存朗读者修改后再\(action)？"
        alert.informativeText = "不保存会放弃当前草稿；取消会返回 App 并保留修改。"
        alert.addButton(withTitle: "保存并\(action)")
        alert.addButton(withTitle: "不保存")
        alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
        alert.beginSheetModal(for: window) { response in
            switch response {
            case .alertFirstButtonReturn: completion(.save)
            case .alertSecondButtonReturn: completion(.discard)
            default: completion(.cancel)
            }
        }
    }

    private func commitLifecycle(_ intent: AppLifecycle.Intent) throws {
        if intent == .restart {
            guard Bundle.main.bundleURL.pathExtension == "app" else {
                throw NSError(domain: "NarrasonAppLifecycle", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "请从 Narrason.app 启动后再重启 App。"])
            }
            // Create exactly one relaunch helper, only after approval. A cancelled
            // prompt must never leave a helper waiting to open another instance.
            let relaunch = Process()
            relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
            relaunch.arguments = ["-c", "for attempt in $(seq 1 150); do if ! kill -0 \"$1\" 2>/dev/null; then exec /usr/bin/open \"$2\"; fi; sleep 0.2; done", "narrason-relaunch", String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundleURL.path]
            try relaunch.run()
        }
        NSApp.terminate(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPopover()
        return true
    }

    func showApplication(_ destination: TerminalApplicationSection) {
        popover.performClose(nil)
        navigation.section = destination
        model.refreshHistory()
        if applicationWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1060, height: 780),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            window.title = "Narrason"
            window.contentMinSize = NSSize(width: 800, height: 580)
            window.isReleasedWhenClosed = false
            window.setFrameAutosaveName("NarrasonApplication")
            window.contentViewController = NSHostingController(rootView: NarrasonApplicationWindow(model: model, navigation: navigation))
            window.center()
            applicationWindow = window
        }
        applicationWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func configureMenus() {
        let menu = NSMenu()
        let appMenu = NSMenu(title: "Narrason")
        appMenu.addItem(withTitle: "关于 Narrason", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let settings = appMenu.addItem(withTitle: "设置项…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏 Narrason", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "隐藏其他", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "显示全部", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 Narrason", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let appItem = NSMenuItem(); appItem.submenu = appMenu; menu.addItem(appItem)
        let editMenu = NSMenu(title: "编辑")
        for (title, action, key) in [("撤销", "undo:", "z"), ("重做", "redo:", "Z"), ("剪切", "cut:", "x"), ("复制", "copy:", "c"), ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a")] {
            editMenu.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        let save = editMenu.addItem(withTitle: "保存朗读者", action: #selector(saveReaders), keyEquivalent: "s")
        save.target = self
        let editItem = NSMenuItem(); editItem.submenu = editMenu; menu.addItem(editItem)
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "前置全部窗口", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        let windowItem = NSMenuItem(); windowItem.submenu = windowMenu; menu.addItem(windowItem)
        NSApp.mainMenu = menu
        NSApp.windowsMenu = windowMenu
    }
    @objc private func openSettings() { showApplication(.settings) }
    @objc private func saveReaders() {
        guard navigation.section == .readers, navigation.readers.isDirty, !navigation.readers.isBusy else { return }
        applicationWindow?.makeFirstResponder(nil)
        Task { await navigation.readers.save() }
    }

    private func showPopover() {
        guard let button = statusItem?.button else { return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
    }
    @objc private func togglePopover() {
        if popover.isShown { popover.performClose(nil) } else { showPopover() }
    }
    @objc private func openApplicationFromStatusItem() { showApplication(.library) }

    private static func menuBarImage() -> NSImage? {
        guard let url = Bundle.main.url(forResource: "NarrasonMenuBarTemplate", withExtension: "png"),
              let source = NSImage(contentsOf: url) else { return nil }
        source.size = NSSize(width: 18, height: 18)
        source.isTemplate = true
        return source
    }
}
