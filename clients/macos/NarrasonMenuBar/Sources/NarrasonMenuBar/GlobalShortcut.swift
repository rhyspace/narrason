import AppKit
import Carbon
import Foundation

enum ShortcutAction: String {
    case startNarration
    case togglePlayback
}

struct NarrasonShortcut: Codable, Equatable {
    let keyCode: UInt16
    let modifiers: UInt
    let keyLabel: String

    static let defaultStartNarration = NarrasonShortcut(keyCode: 47, modifiers: shortcutModifiers(.command), keyLabel: ".")
    static let defaultTogglePlayback = NarrasonShortcut(keyCode: 43, modifiers: shortcutModifiers(.command), keyLabel: ",")

    var modifierFlags: NSEvent.ModifierFlags {
        NSEvent.ModifierFlags(rawValue: modifiers)
    }

    var displayName: String {
        var result = ""
        if modifierFlags.contains(.control) { result += "⌃" }
        if modifierFlags.contains(.option) { result += "⌥" }
        if modifierFlags.contains(.shift) { result += "⇧" }
        if modifierFlags.contains(.command) { result += "⌘" }
        return result + keyLabel
    }

    init(keyCode: UInt16, modifiers: UInt, keyLabel: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyLabel = keyLabel
    }

    init?(event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(Self.recordableModifiers)
        guard !modifiers.isEmpty, let keyLabel = Self.keyLabel(for: event) else { return nil }
        self.init(keyCode: event.keyCode, modifiers: modifiers.rawValue, keyLabel: keyLabel)
    }

    func matches(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, event.keyCode == keyCode else { return false }
        let eventModifiers = event.modifierFlags.intersection(Self.recordableModifiers)
        return eventModifiers.rawValue == modifiers
    }

    private static let recordableModifiers: NSEvent.ModifierFlags = [.command, .option, .control, .shift]

    private static func keyLabel(for event: NSEvent) -> String? {
        if let characters = event.charactersIgnoringModifiers?.trimmingCharacters(in: .whitespacesAndNewlines),
           characters.count == 1,
           characters.unicodeScalars.first.map({ $0.value >= 0x20 }) == true {
            return characters.uppercased()
        }

        switch event.keyCode {
        case 36: return "↩"
        case 48: return "⇥"
        case 49: return "Space"
        case 51: return "⌫"
        case 53: return "⎋"
        case 117: return "⌦"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        case 122: return "F1"
        case 120: return "F2"
        case 99: return "F3"
        case 118: return "F4"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 100: return "F8"
        case 101: return "F9"
        case 109: return "F10"
        case 103: return "F11"
        case 111: return "F12"
        case 105: return "F13"
        case 107: return "F14"
        case 113: return "F15"
        case 106: return "F16"
        case 64: return "F17"
        case 79: return "F18"
        case 80: return "F19"
        case 90: return "F20"
        default: return nil
        }
    }

    private static func shortcutModifiers(_ flags: NSEvent.ModifierFlags...) -> UInt {
        flags.reduce(into: NSEvent.ModifierFlags()) { result, flag in result.insert(flag) }.rawValue
    }
}

final class GlobalShortcutMonitor {
    private enum HotKeyID: UInt32 {
        case startNarration = 1
        case togglePlayback = 2
    }

    private static let signature: OSType = 0x4E415253 // NARS

    private var localMonitor: Any?
    private var eventHandler: EventHandlerRef?
    private var startNarrationHotKey: EventHotKeyRef?
    private var togglePlaybackHotKey: EventHotKeyRef?

    private var startNarrationShortcut: NarrasonShortcut
    private var togglePlaybackShortcut: NarrasonShortcut
    private let onStartNarration: () -> Void
    private let onTogglePlayback: () -> Void
    private let onShortcutCaptured: (NarrasonShortcut) -> Void
    private let onRecordingCancelled: () -> Void
    private let onInvalidShortcut: () -> Void

    private var isRecording = false

    init(
        startNarrationShortcut: NarrasonShortcut,
        togglePlaybackShortcut: NarrasonShortcut,
        onStartNarration: @escaping () -> Void,
        onTogglePlayback: @escaping () -> Void,
        onShortcutCaptured: @escaping (NarrasonShortcut) -> Void,
        onRecordingCancelled: @escaping () -> Void,
        onInvalidShortcut: @escaping () -> Void
    ) {
        self.startNarrationShortcut = startNarrationShortcut
        self.togglePlaybackShortcut = togglePlaybackShortcut
        self.onStartNarration = onStartNarration
        self.onTogglePlayback = onTogglePlayback
        self.onShortcutCaptured = onShortcutCaptured
        self.onRecordingCancelled = onRecordingCancelled
        self.onInvalidShortcut = onInvalidShortcut
        installRecordingMonitor()
        installHotKeyHandler()
        guard registerHotKeys() else {
            NSLog("Narrason could not register the initial global shortcuts")
            return
        }
    }

    deinit {
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        unregisterHotKeys()
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }

    func update(startNarrationShortcut: NarrasonShortcut, togglePlaybackShortcut: NarrasonShortcut) -> Bool {
        let previousStart = self.startNarrationShortcut
        let previousToggle = self.togglePlaybackShortcut
        unregisterHotKeys()
        self.startNarrationShortcut = startNarrationShortcut
        self.togglePlaybackShortcut = togglePlaybackShortcut
        if registerHotKeys() { return true }

        unregisterHotKeys()
        self.startNarrationShortcut = previousStart
        self.togglePlaybackShortcut = previousToggle
        _ = registerHotKeys()
        return false
    }

    func beginRecording() {
        isRecording = true
    }

    func finishRecording() {
        isRecording = false
    }

    private func installRecordingMonitor() {
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.captureRecordingKey(event) ?? event
        }
    }

    private func installHotKeyHandler() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            Self.hotKeyHandler,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandler
        )
        guard status == noErr else {
            NSLog("Narrason could not install global hot key handler: %d", status)
            return
        }
    }

    private func registerHotKeys() -> Bool {
        guard eventHandler != nil else { return false }
        var startReference: EventHotKeyRef?
        var toggleReference: EventHotKeyRef?
        let startStatus = RegisterEventHotKey(
            UInt32(startNarrationShortcut.keyCode),
            Self.carbonModifiers(for: startNarrationShortcut.modifierFlags),
            EventHotKeyID(signature: Self.signature, id: HotKeyID.startNarration.rawValue),
            GetApplicationEventTarget(),
            0,
            &startReference
        )
        guard startStatus == noErr else {
            NSLog("Narrason could not register start shortcut: %d", startStatus)
            return false
        }

        let toggleStatus = RegisterEventHotKey(
            UInt32(togglePlaybackShortcut.keyCode),
            Self.carbonModifiers(for: togglePlaybackShortcut.modifierFlags),
            EventHotKeyID(signature: Self.signature, id: HotKeyID.togglePlayback.rawValue),
            GetApplicationEventTarget(),
            0,
            &toggleReference
        )
        guard toggleStatus == noErr else {
            if let startReference { UnregisterEventHotKey(startReference) }
            NSLog("Narrason could not register pause/resume shortcut: %d", toggleStatus)
            return false
        }

        startNarrationHotKey = startReference
        togglePlaybackHotKey = toggleReference
        return true
    }

    private func unregisterHotKeys() {
        if let startNarrationHotKey { UnregisterEventHotKey(startNarrationHotKey) }
        if let togglePlaybackHotKey { UnregisterEventHotKey(togglePlaybackHotKey) }
        startNarrationHotKey = nil
        togglePlaybackHotKey = nil
    }

    private func captureRecordingKey(_ event: NSEvent) -> NSEvent? {
        guard isRecording, !event.isARepeat else { return event }
        if event.keyCode == 53 {
            finishRecording()
            onRecordingCancelled()
        } else if let shortcut = NarrasonShortcut(event: event) {
            finishRecording()
            onShortcutCaptured(shortcut)
        } else {
            onInvalidShortcut()
        }
        return nil
    }

    private func handleHotKeyEvent(_ event: EventRef?) -> OSStatus {
        guard let event else { return noErr }
        var identifier = EventHotKeyID()
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &identifier
        )
        guard status == noErr, identifier.signature == Self.signature else { return noErr }
        switch HotKeyID(rawValue: identifier.id) {
        case .startNarration:
            onStartNarration()
        case .togglePlayback:
            onTogglePlayback()
        case nil:
            break
        }
        return noErr
    }

    private static let hotKeyHandler: EventHandlerUPP = { _, event, userData in
        guard let userData else { return noErr }
        let monitor = Unmanaged<GlobalShortcutMonitor>.fromOpaque(userData).takeUnretainedValue()
        return monitor.handleHotKeyEvent(event)
    }

    private static func carbonModifiers(for flags: NSEvent.ModifierFlags) -> UInt32 {
        var modifiers: UInt32 = 0
        if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
        if flags.contains(.option) { modifiers |= UInt32(optionKey) }
        if flags.contains(.control) { modifiers |= UInt32(controlKey) }
        if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        return modifiers
    }
}
