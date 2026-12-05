import Carbon.HIToolbox

/// A system-wide shortcut via Carbon hot keys, which need no Accessibility
/// permission. Registration fails quietly if another app owns the combination.
@MainActor
final class GlobalHotKey {
    /// A ⌃⌥⌘ key, and the id that tells its presses apart from another shortcut's.
    struct Shortcut {
        static let showWindow = Shortcut(keyCode: UInt32(kVK_ANSI_R), letter: "R", id: 1)
        static let quickRun = Shortcut(keyCode: UInt32(kVK_ANSI_P), letter: "P", id: 2)

        let keyCode: UInt32
        let letter: String
        let id: UInt32

        var displayString: String { "\u{2303}\u{2325}\u{2318}\(letter)" }
    }

    private static let modifiers = UInt32(controlKey | optionKey | cmdKey)
    private static let signature: OSType = "SRBR".utf8.reduce(0) { $0 << 8 | OSType($1) }

    private let shortcut: Shortcut
    private let onPress: @MainActor () -> Void
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    init(_ shortcut: Shortcut, onPress: @escaping @MainActor () -> Void) {
        self.shortcut = shortcut
        self.onPress = onPress
    }

    /// Every handler sees every hot key, so each one passes on presses that aren't its own.
    func register() {
        guard hotKey == nil else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        // `self` travels through the C callback unretained; unregister() runs first.
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                var pressed = EventHotKeyID()
                GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout<EventHotKeyID>.size, nil, &pressed
                )
                let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
                let handled = MainActor.assumeIsolated { hotKey.handle(pressed) }
                return handled ? noErr : OSStatus(eventNotHandledErr)
            },
            1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handler
        )
        let id = EventHotKeyID(signature: Self.signature, id: shortcut.id)
        RegisterEventHotKey(shortcut.keyCode, Self.modifiers, id, GetApplicationEventTarget(), 0, &hotKey)
    }

    func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
    }

    private func handle(_ pressed: EventHotKeyID) -> Bool {
        guard pressed.signature == Self.signature, pressed.id == shortcut.id else { return false }
        onPress()
        return true
    }
}
