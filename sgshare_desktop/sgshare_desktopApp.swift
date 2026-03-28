//
//  sgshare_desktopApp.swift
//  sgshare_desktop
//
//  Created by Julius Hunold on 2026-03-28.
//

import AppKit
import SwiftUI

private enum ShareBranding {
    static let symbolName = "square.and.arrow.up.circle.fill"
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let symbolImage = NSImage(
            systemSymbolName: ShareBranding.symbolName,
            accessibilityDescription: "sgShare"
        ) else {
            return
        }

        symbolImage.size = NSSize(width: 512, height: 512)
        NSApplication.shared.applicationIconImage = symbolImage
    }
}

@main
struct sgshare_desktopApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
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

        WindowGroup("Status", id: "status") {
            StatusOverviewView()
                .environment(model)
        }
        .defaultSize(width: 980, height: 700)

        Settings {
            SettingsView()
                .environment(model)
        }

        MenuBarExtra {
            MenuBarMenu()
                .environment(model)
        } label: {
            Image(systemName: ShareBranding.symbolName)
        }
        .menuBarExtraStyle(.window)
        .commands {
            SecretCommands()
        }
    }
}

private struct MenuBarMenu: View {
    @Environment(ShareAppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @State private var isDropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                openWindow(id: "status")
            } label: {
                Label("Status-Übersicht", systemImage: "chart.bar.doc.horizontal")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.borderedProminent)

            Divider()

            Text("Schnellaktionen")
                .font(.headline)

            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.35),
                    style: StrokeStyle(lineWidth: 1.5, dash: [6])
                )
                .background(
                    (isDropTargeted ? Color.accentColor.opacity(0.12) : Color.clear),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
                .frame(height: 84)
                .overlay {
                    VStack(spacing: 4) {
                        Image(systemName: "doc.badge.plus")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                        Text("Dateien hier ablegen")
                            .font(.subheadline)
                        Text("Sofort-Upload")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .dropDestination(for: URL.self) { items, _ in
                    let fileURLs = items.filter { $0.isFileURL }
                    guard !fileURLs.isEmpty else { return false }
                    model.quickShareDroppedFiles(fileURLs)
                    return true
                } isTargeted: { targeted in
                    isDropTargeted = targeted
                }

            HStack(spacing: 8) {
                Button {
                    openWindow(id: "composer")
                } label: {
                    Label("Upload", systemImage: "arrow.up.circle")
                }
                .buttonStyle(.borderedProminent)

                Button {
                    openWindow(id: "download")
                } label: {
                    Label("Download", systemImage: "arrow.down.circle")
                }
                .buttonStyle(.bordered)

                Button {
                    openWindow(id: "status")
                } label: {
                    Label("Status", systemImage: "chart.bar.doc.horizontal")
                }
                .buttonStyle(.bordered)
            }

            Divider()

            HStack(spacing: 8) {
                Button("Einstellungen") {
                    openSettings()
                }
                .buttonStyle(.bordered)

                Button("History sync") {
                    Task {
                        await model.syncLocalHistoryWithServer()
                    }
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(12)
        .frame(width: 320)
        .onTapGesture {
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

private struct SecretCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandMenu("Secrets") {
            Button("Status-Übersicht") {
                openWindow(id: "status")
            }
            .keyboardShortcut("s", modifiers: [.command, .shift])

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
