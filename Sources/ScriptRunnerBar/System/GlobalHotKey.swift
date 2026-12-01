import Carbon.HIToolbox

/// A system-wide shortcut via Carbon hot keys, which need no Accessibility
/// permission. Registration fails quietly if another app owns the combination.
@MainActor
final class GlobalHotKey {
    static let displayString = "\u{2303}\u{2325}\u{2318}R"
    private static let keyCode = UInt32(kVK_ANSI_R)
    private static let modifiers = UInt32(controlKey | optionKey | cmdKey)
    private static let signature: OSType = "SRBR".utf8.reduce(0) { $0 << 8 | OSType($1) }

    private let onPress: @MainActor () -> Void
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    init(onPress: @escaping @MainActor () -> Void) {
        self.onPress = onPress
    }

    func register() {
        guard hotKey == nil else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        // `self` travels through the C callback unretained; unregister() runs first.
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData in
                guard let userData else { return OSStatus(eventNotHandledErr) }
                let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
                MainActor.assumeIsolated { hotKey.onPress() }
                return noErr
            },
            1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handler
        )
        let id = EventHotKeyID(signature: Self.signature, id: 1)
        RegisterEventHotKey(Self.keyCode, Self.modifiers, id, GetApplicationEventTarget(), 0, &hotKey)
    }

    func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
    }
}
