import AppKit
import Foundation
import Testing
@testable import RemoteBuddy

@Suite("HID-entry shortcuts")
struct HIDEntryShortcutTests {
    private let optionBacktick = CustomKeyboardShortcut(keyCode: 50, modifierFlags: [.option], keyLabel: "`")
    private let controlShiftR = CustomKeyboardShortcut(keyCode: 15, modifierFlags: [.control, .shift], keyLabel: "R")

    @Test func routingKeyIgnoresModifierSide() {
        let left = CustomKeyboardShortcut(
            keyCode: 50,
            modifierFlags: NSEvent.ModifierFlags(rawValue: NSEvent.ModifierFlags.option.rawValue | UInt(NX_DEVICELALTKEYMASK)),
            keyLabel: "`"
        )
        #expect(left.routingKey == optionBacktick.routingKey)
        #expect(controlShiftR.routingKey != optionBacktick.routingKey)
    }

    @Test func registryMatchesOnlyListedShortcuts() {
        let registry = HIDEntryShortcutRegistry()
        registry.update([optionBacktick])
        #expect(registry.contains(optionBacktick))
        #expect(!registry.contains(controlShiftR))
        registry.update([])
        #expect(!registry.contains(optionBacktick))
    }

    @Test @MainActor func addRejectsDuplicatesVoiceShortcutAndKeysAlreadyAtHIDEntry() {
        let settings = AppSettings(defaults: EphemeralUserDefaults())
        settings.voiceKeyMode = .shortcut(controlShiftR)
        #expect(settings.voiceHIDEntryShortcut == controlShiftR)
        #expect(settings.addHIDEntryShortcut(optionBacktick) == .added)
        #expect(settings.addHIDEntryShortcut(optionBacktick) == .duplicate)
        #expect(settings.addHIDEntryShortcut(controlShiftR) == .duplicate)
        #expect(settings.addHIDEntryShortcut(StandaloneKeyboardModifier.leftCommand.shortcut) == .alreadyHIDEntry)
        let bareF6 = CustomKeyboardShortcut(keyCode: 97, modifierFlags: [], keyLabel: "F6")
        #expect(settings.addHIDEntryShortcut(bareF6) == .alreadyHIDEntry)
        #expect(settings.hidEntryShortcuts == [optionBacktick])
        settings.removeHIDEntryShortcut(optionBacktick)
        #expect(settings.hidEntryShortcuts.isEmpty)
    }

    @Test @MainActor func settingsChangesReachTheInjectedRegistryOnly() {
        let registry = HIDEntryShortcutRegistry()
        let settings = AppSettings(defaults: EphemeralUserDefaults(), hidEntryRegistry: registry)
        settings.voiceKeyMode = .shortcut(controlShiftR)
        #expect(registry.contains(controlShiftR))
        #expect(!registry.contains(optionBacktick))
        settings.addHIDEntryShortcut(optionBacktick)
        #expect(registry.contains(optionBacktick))
        settings.removeHIDEntryShortcut(optionBacktick)
        #expect(!registry.contains(optionBacktick))
        settings.voiceKeyMode = .function
        #expect(!registry.contains(controlShiftR))
    }

    @Test @MainActor func loadedListIsRoutedAtLaunch() {
        let defaults = EphemeralUserDefaults()
        AppSettings(defaults: defaults).addHIDEntryShortcut(optionBacktick)
        let registry = HIDEntryShortcutRegistry()
        _ = AppSettings(defaults: defaults, hidEntryRegistry: registry)
        #expect(registry.contains(optionBacktick))
    }

    @Test @MainActor func listPersistsAcrossLaunches() {
        let defaults = EphemeralUserDefaults()
        let settings = AppSettings(defaults: defaults)
        settings.addHIDEntryShortcut(optionBacktick)
        #expect(AppSettings(defaults: defaults).hidEntryShortcuts == [optionBacktick])
    }

    @Test @MainActor func modifierOnlyVoiceKeyHasNoShortcutEntry() {
        let settings = AppSettings(defaults: EphemeralUserDefaults())
        settings.voiceKeyMode = .function
        #expect(settings.voiceHIDEntryShortcut == nil)
    }

    @Test @MainActor func boundTriggersListMappingsThatSendTheShortcut() {
        let settings = AppSettings(defaults: EphemeralUserDefaults())
        settings.setBaseBinding(
            ConfiguredButtonAction(action: .customShortcut, shortcut: optionBacktick),
            for: .power,
            trigger: .longPress,
            profileID: settings.selectedRemoteProfileID
        )
        #expect(settings.boundButtonTriggers(for: optionBacktick)
            .contains(.init(button: .power, trigger: .longPress, applicationName: nil)))
        #expect(settings.boundButtonTriggers(for: controlShiftR).isEmpty)
    }

    @Test @MainActor func boundTriggersIncludeApplicationOnlyOverrides() {
        let settings = AppSettings(defaults: EphemeralUserDefaults())
        settings.addApplicationButtonProfile(bundleID: "com.google.Chrome", name: "Chrome")
        settings.setApplicationScopedAction(
            ConfiguredButtonAction(action: .customShortcut, shortcut: optionBacktick),
            bundleID: "com.google.Chrome",
            button: .power,
            trigger: .longPress
        )
        #expect(settings.boundButtonTriggers(for: optionBacktick)
            == [.init(button: .power, trigger: .longPress, applicationName: "Chrome")])
    }
}
