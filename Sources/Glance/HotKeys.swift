import Carbon.HIToolbox

private func glanceHotKeyHandler(
    _ next: EventHandlerCallRef?, _ event: EventRef?, _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(
        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
        nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID
    )
    guard status == noErr else { return status }
    let id = hotKeyID.id
    Task { @MainActor in HotKeyCenter.shared.fire(id) }
    return noErr
}

/// Thin wrapper over Carbon's RegisterEventHotKey (needs no Accessibility permission).
@MainActor
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var actions: [UInt32: @MainActor () -> Void] = [:]
    private var handlerInstalled = false

    @discardableResult
    func register(id: UInt32, shortcut: Shortcut, action: @escaping @MainActor () -> Void) -> Bool {
        installHandlerIfNeeded()
        unregister(id: id)
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x474C4E43), id: id) // "GLNC"
        let status = RegisterEventHotKey(
            UInt32(shortcut.keyCode), UInt32(shortcut.modifiers), hotKeyID,
            GetApplicationEventTarget(), 0, &ref
        )
        guard status == noErr, let ref else { return false }
        refs[id] = ref
        actions[id] = action
        return true
    }

    func unregister(id: UInt32) {
        if let ref = refs[id] { UnregisterEventHotKey(ref) }
        refs[id] = nil
        actions[id] = nil
    }

    func fire(_ id: UInt32) { actions[id]?() }

    private func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(GetApplicationEventTarget(), glanceHotKeyHandler, 1, &spec, nil, nil)
    }
}

/// Keeps the registered global shortcuts in sync with Preferences.
@MainActor
final class HotKeyManager {
    static let shared = HotKeyManager()

    private enum ID { static let ask: UInt32 = 1; static let open: UInt32 = 2 }
    private var active: [UInt32: String] = [:]
    private var suspended = false

    func reload() {
        guard !suspended else { return }
        apply(id: ID.ask, raw: Prefs.shared.askShortcut) { CaptureController.shared.toggle() }
        apply(id: ID.open, raw: Prefs.shared.openShortcut) { HistoryWindowController.shared.show() }
    }

    /// Called while a shortcut is being recorded so the current ones don't fire.
    func suspend() {
        suspended = true
        for id in active.keys { HotKeyCenter.shared.unregister(id: id) }
        active = [:]
    }

    func resume() {
        suspended = false
        reload()
    }

    private func apply(id: UInt32, raw: String, action: @escaping @MainActor () -> Void) {
        if active[id] == raw { return }
        HotKeyCenter.shared.unregister(id: id)
        active[id] = nil
        guard let shortcut = Shortcut(raw: raw) else { return }
        if HotKeyCenter.shared.register(id: id, shortcut: shortcut, action: action) {
            active[id] = raw
        }
    }
}
