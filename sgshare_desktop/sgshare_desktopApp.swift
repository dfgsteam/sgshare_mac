//
//  sgshare_desktopApp.swift
//  sgshare_desktop
//
//  Created by Julius Hunold on 2026-03-28.
//

import SwiftUI

@main
struct sgshare_desktopApp: App {
    @State private var model = ShareAppModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(model)
        }
        .defaultSize(width: 1180, height: 760)

        WindowGroup("Teilen", id: "composer") {
            ComposeShareView()
                .environment(model)
        }
        .defaultSize(width: 720, height: 760)

        WindowGroup("Download", id: "download") {
            SecretDownloadView()
                .environment(model)
        }
        .defaultSize(width: 560, height: 360)

        Settings {
            SettingsView()
                .environment(model)
        }

        MenuBarExtra {
            MenuBarMenu()
                .environment(model)
        } label: {
            Label("sgShare", systemImage: "lock.shield")
        }
        .commands {
            SecretCommands()
        }
    }
}

private struct MenuBarMenu: View {
    @Environment(ShareAppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button("Neues Secret erstellen") {
            openWindow(id: "composer")
        }

        Button("Secret abrufen") {
            openWindow(id: "download")
        }

        Divider()

        Button("History synchronisieren") {
            Task {
                await model.syncLocalHistoryWithServer()
            }
        }

        Button("Einstellungen") {
            openSettings()
        }

        Divider()

        Button("sgShare öffnen") {
            NSApp.activate(ignoringOtherApps: true)
        }

        Button("Beenden") {
            NSApplication.shared.terminate(nil)
        }
    }
}

private struct SecretCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandMenu("Secrets") {
            Button("Secret herunterladen") {
                openWindow(id: "download")
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])
        }

        CommandGroup(after: .appSettings) {
            Divider()

            Button("Neues Teilen") {
                openWindow(id: "composer")
            }
            .keyboardShortcut("n")
        }
    }
}
