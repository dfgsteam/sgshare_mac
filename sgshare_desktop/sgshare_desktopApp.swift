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

    static func appIconImage(size: CGFloat = 1024) -> NSImage {
        let canvasSize = NSSize(width: size, height: size)
        let image = NSImage(size: canvasSize)

        image.lockFocus()
        defer { image.unlockFocus() }

        NSColor.clear.setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: canvasSize)).fill()

        let iconRect = NSRect(x: size * 0.06, y: size * 0.06, width: size * 0.88, height: size * 0.88)
        let iconCorner = size * 0.22
        let iconPath = NSBezierPath(roundedRect: iconRect, xRadius: iconCorner, yRadius: iconCorner)

        let baseGradient = NSGradient(colors: [
            NSColor(calibratedRed: 0.77, green: 0.73, blue: 0.98, alpha: 1.0),
            NSColor(calibratedRed: 0.57, green: 0.49, blue: 0.90, alpha: 1.0),
            NSColor(calibratedRed: 0.42, green: 0.35, blue: 0.78, alpha: 1.0)
        ])!
        baseGradient.draw(in: iconPath, angle: -45)

        let topGlossPath = NSBezierPath(roundedRect: iconRect.insetBy(dx: size * 0.01, dy: size * 0.01), xRadius: iconCorner * 0.95, yRadius: iconCorner * 0.95)
        let topGloss = NSGradient(colors: [
            NSColor.white.withAlphaComponent(0.42),
            NSColor.white.withAlphaComponent(0.05),
            NSColor.clear
        ])!
        topGloss.draw(in: topGlossPath, angle: 90)

        let outerStroke = NSBezierPath(roundedRect: iconRect, xRadius: iconCorner, yRadius: iconCorner)
        NSColor.white.withAlphaComponent(0.45).setStroke()
        outerStroke.lineWidth = size * 0.014
        outerStroke.stroke()

        let innerStrokeRect = iconRect.insetBy(dx: size * 0.03, dy: size * 0.03)
        let innerStroke = NSBezierPath(roundedRect: innerStrokeRect, xRadius: iconCorner * 0.78, yRadius: iconCorner * 0.78)
        NSColor.black.withAlphaComponent(0.16).setStroke()
        innerStroke.lineWidth = size * 0.008
        innerStroke.stroke()

        let glyphRect = NSRect(x: size * 0.26, y: size * 0.21, width: size * 0.48, height: size * 0.52)
        let squareRect = NSRect(
            x: glyphRect.minX,
            y: glyphRect.minY,
            width: glyphRect.width,
            height: glyphRect.height * 0.55
        )

        let squarePath = NSBezierPath(
            roundedRect: squareRect,
            xRadius: size * 0.055,
            yRadius: size * 0.055
        )
        NSColor.white.withAlphaComponent(0.97).setStroke()
        squarePath.lineWidth = size * 0.04
        squarePath.stroke()

        let shaftPath = NSBezierPath()
        shaftPath.move(to: NSPoint(x: glyphRect.midX, y: squareRect.maxY - size * 0.02))
        shaftPath.line(to: NSPoint(x: glyphRect.midX, y: glyphRect.maxY))
        shaftPath.lineWidth = size * 0.045
        shaftPath.lineCapStyle = .round
        shaftPath.lineJoinStyle = .round
        NSColor.white.withAlphaComponent(0.98).setStroke()
        shaftPath.stroke()

        let arrowPath = NSBezierPath()
        arrowPath.move(to: NSPoint(x: glyphRect.midX - size * 0.095, y: glyphRect.maxY - size * 0.09))
        arrowPath.line(to: NSPoint(x: glyphRect.midX, y: glyphRect.maxY + size * 0.02))
        arrowPath.line(to: NSPoint(x: glyphRect.midX + size * 0.095, y: glyphRect.maxY - size * 0.09))
        arrowPath.lineWidth = size * 0.045
        arrowPath.lineCapStyle = .round
        arrowPath.lineJoinStyle = .round
        NSColor.white.withAlphaComponent(0.98).setStroke()
        arrowPath.stroke()

        return image
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.applicationIconImage = ShareBranding.appIconImage(size: 1024)
        GlobalHotKeyManager.shared.start()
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
                .background(WindowActionInstaller())
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
                .toolbar(removing: .title)
                .containerBackground(.regularMaterial, for: .window)
        }
        .defaultSize(width: 1180, height: 760)
        .windowToolbarStyle(.unified(showsTitle: false))

        WindowGroup("Teilen", id: "composer") {
            ComposeShareView()
                .environment(model)
                .background(WindowActionInstaller())
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
                .toolbar(removing: .title)
                .containerBackground(.thinMaterial, for: .window)
        }
        .defaultSize(width: 720, height: 760)
        .windowToolbarStyle(.unified(showsTitle: false))

        WindowGroup("Download", id: "download") {
            SecretDownloadView()
                .environment(model)
                .background(WindowActionInstaller())
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
                .toolbar(removing: .title)
                .containerBackground(.thinMaterial, for: .window)
        }
        .defaultSize(width: 560, height: 360)
        .windowToolbarStyle(.unified(showsTitle: false))

        WindowGroup("Status", id: "status") {
            StatusOverviewView()
                .environment(model)
                .background(WindowActionInstaller())
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
                .toolbar(removing: .title)
                .containerBackground(.regularMaterial, for: .window)
        }
        .defaultSize(width: 980, height: 700)
        .windowToolbarStyle(.unified(showsTitle: false))

        Settings {
            SettingsView()
                .environment(model)
                .background(WindowActionInstaller())
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
                .toolbar(removing: .title)
                .containerBackground(.thinMaterial, for: .window)
        }
        .windowToolbarStyle(.unified(showsTitle: false))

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
        .background(
            LinearGradient(
                colors: [Color.accentColor.opacity(0.12), Color.clear],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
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
