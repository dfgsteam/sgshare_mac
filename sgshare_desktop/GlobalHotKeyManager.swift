import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor
final class AppWindowRouter {
    static let shared = AppWindowRouter()

    private var openWindowHandler: ((String) -> Void)?

    func install(openWindow: OpenWindowAction) {
        openWindowHandler = { id in
            openWindow(id: id)
        }
    }

    func open(windowID: String) {
        NSApp.activate(ignoringOtherApps: true)
        openWindowHandler?(windowID)
        focusVisibleWindows()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            NSApp.activate(ignoringOtherApps: true)
            self.focusVisibleWindows()
        }
    }

    private func focusVisibleWindows() {
        for window in NSApp.windows where window.isVisible {
            window.orderFrontRegardless()
        }
        NSApp.keyWindow?.makeKeyAndOrderFront(nil)
        NSApp.mainWindow?.makeKeyAndOrderFront(nil)
    }
}

struct WindowActionInstaller: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .task {
                AppWindowRouter.shared.install(openWindow: openWindow)
            }
    }
}

@MainActor
final class GlobalHotKeyManager {
    static let shared = GlobalHotKeyManager()

    private enum ShortcutAction: UInt32, CaseIterable {
        case openComposer = 1
        case openDownload = 2

        var windowID: String {
            switch self {
            case .openComposer:
                "composer"
            case .openDownload:
                "download"
            }
        }
    }

    private struct ShortcutDefinition {
        let action: ShortcutAction
        let keyCode: UInt32
        let modifiers: UInt32
    }

    private let settingsStore = ShareSettingsStore()
    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRefs: [ShortcutAction: EventHotKeyRef] = [:]

    private init() {
        installEventHandlerIfNeeded()
    }

    func start() {
        refreshRegistration()
    }

    func refreshRegistration() {
        unregisterAll()

        guard settingsStore.loadGlobalShortcutsEnabled() else { return }

        for shortcut in shortcutDefinitions {
            var hotKeyRef: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: hotKeySignature, id: shortcut.action.rawValue)
            let status = RegisterEventHotKey(
                shortcut.keyCode,
                shortcut.modifiers,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &hotKeyRef
            )

            if status == noErr, let hotKeyRef {
                hotKeyRefs[shortcut.action] = hotKeyRef
            }
        }
    }

    private var shortcutDefinitions: [ShortcutDefinition] {
        [
            ShortcutDefinition(
                action: .openComposer,
                keyCode: UInt32(kVK_ANSI_N),
                modifiers: UInt32(cmdKey | optionKey)
            ),
            ShortcutDefinition(
                action: .openDownload,
                keyCode: UInt32(kVK_ANSI_D),
                modifiers: UInt32(cmdKey | optionKey)
            )
        ]
    }

    private var hotKeySignature: OSType {
        fourCharCode("SGSH")
    }

    private func installEventHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let userData, let event else {
                    return noErr
                }

                let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                return manager.handleEvent(event)
            },
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandlerRef
        )
    }

    private func handleEvent(_ event: EventRef) -> OSStatus {
        var hotKeyID = EventHotKeyID()
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &hotKeyID
        )

        guard status == noErr, hotKeyID.signature == hotKeySignature else {
            return noErr
        }

        guard let action = ShortcutAction(rawValue: hotKeyID.id) else {
            return noErr
        }

        AppWindowRouter.shared.open(windowID: action.windowID)
        return noErr
    }

    private func unregisterAll() {
        for hotKeyRef in hotKeyRefs.values {
            UnregisterEventHotKey(hotKeyRef)
        }
        hotKeyRefs.removeAll()
    }

    private func fourCharCode(_ string: String) -> OSType {
        string.utf8.reduce(0) { partialResult, character in
            (partialResult << 8) + OSType(character)
        }
    }
}
