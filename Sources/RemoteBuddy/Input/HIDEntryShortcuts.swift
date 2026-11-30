import AppKit
import Foundation

/// Identifies a shortcut by key and modifier family, ignoring left/right sides,
/// so a recorded ⌥` matches a mapped ⌥` regardless of which Option key was used.
struct ShortcutRoutingKey: Hashable {
    let keyCode: UInt16
    let modifiers: UInt
}

extension CustomKeyboardShortcut {
    var routingKey: ShortcutRoutingKey {
        ShortcutRoutingKey(
            keyCode: keyCode,
            modifiers: modifierFlags.intersection(Self.supportedModifiers).rawValue
        )
    }
}

/// Shortcuts posted at the HID entry point. Input methods such as Doubao detect their
/// hotkeys with an HID-level tap and never see shortcuts posted at the session entry.
final class HIDEntryShortcutRegistry: @unchecked Sendable {
    static let shared = HIDEntryShortcutRegistry()

    private let lock = NSLock()
    private var keys = Set<ShortcutRoutingKey>()

    func update(_ shortcuts: [CustomKeyboardShortcut]) {
        let updated = Set(shortcuts.map(\.routingKey))
        lock.withLock { keys = updated }
    }

    func contains(_ shortcut: CustomKeyboardShortcut) -> Bool {
        let key = shortcut.routingKey
        return lock.withLock { keys.contains(key) }
    }
}
