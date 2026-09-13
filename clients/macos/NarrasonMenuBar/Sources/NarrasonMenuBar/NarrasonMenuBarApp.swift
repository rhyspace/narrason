import AppKit
import Combine
import SwiftUI

@main
struct NarrasonMenuBarApp: App {
    @NSApplicationDelegateAdaptor(MenuBarAppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings { EmptyView() }
    }
}

@MainActor
final class MenuBarAppDelegate: NSObject, NSApplicationDelegate {
    private let model = MenuBarModel()
    private let popover = NSPopover()
    private var settingsWindow: NSWindow?
    private var statusItem: NSStatusItem?
    private var stateCancellable: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem = item
        if let button = item.button {
            button.image = Self.menuBarImage()
            button.imagePosition = .imageOnly
            button.toolTip = "Narrason"
            button.target = self
            button.action = #selector(togglePopover)
        }

        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 288, height: 320)
        popover.contentViewController = NSHostingController(rootView: MenuBarContent(model: model, openSettings: { [weak self] in self?.showSettings() }))

        stateCancellable = model.$serviceState.sink { [weak self] state in
            self?.statusItem?.button?.alphaValue = state.menuBarOpacity
        }

        DispatchQueue.main.async { [weak self] in self?.showPopover() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPopover()
        return true
    }

    private func showSettings() {
        popover.performClose(nil)
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 580, height: 470),
                                  styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            window.title = "Narrason 设置"
            window.isReleasedWhenClosed = false
            window.contentViewController = NSHostingController(rootView: NativeSettingsView(model: model))
            window.center()
            settingsWindow = window
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showPopover() {
        guard let button = statusItem?.button else { return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func togglePopover() {
        if popover.isShown { popover.performClose(nil) } else { showPopover() }
    }

    private static func menuBarImage() -> NSImage? {
        guard let url = Bundle.main.url(forResource: "NarrasonMenuBarTemplate", withExtension: "png"),
              let source = NSImage(contentsOf: url) else { return nil }
        source.size = NSSize(width: 18, height: 18)
        source.isTemplate = true
        return source
    }
}
