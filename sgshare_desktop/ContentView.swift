import AppKit
import SwiftUI

struct ContentView: View {
    @Environment(ShareAppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        NavigationSplitView {
            List(selection: selectionBinding) {
                Section("Lokaler Verlauf") {
                    if model.records.isEmpty {
                        ContentUnavailableView(
                            "Noch keine Shares",
                            systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90"
                        )
                        .frame(maxWidth: .infinity, minHeight: 180)
                        .listRowInsets(EdgeInsets())
                    } else {
                        ForEach(model.records) { record in
                            RecordRow(record: record)
                                .tag(record.id)
                        }
                    }
                }

                Section("Server-Ereignisse") {
                    if model.selectedRecord != nil, !model.selectedRecordHistory.isEmpty {
                        ForEach(model.selectedRecordHistory) { entry in
                            AuditEntryRow(entry: entry)
                        }
                    } else if model.remoteHistory.isEmpty {
                        Text(model.apiKey.isEmpty ? "API-Key in Einstellungen eintragen, um den Server-Verlauf zu laden." : "Keine Einträge geladen.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.remoteHistory) { entry in
                            AuditEntryRow(entry: entry)
                        }
                    }
                }
            }
            .navigationTitle("sgShare")
            .toolbar {
                ToolbarItemGroup {
                    Button {
                        openWindow(id: "composer")
                    } label: {
                        Label("Erstellen", systemImage: "plus.circle")
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut("n")

                    Button {
                        openWindow(id: "download")
                    } label: {
                        Label("Abrufen", systemImage: "arrow.down.circle")
                    }
                    .buttonStyle(.bordered)

                    Button {
                        Task {
                            await model.refreshRemoteHistory()
                        }
                    } label: {
                        Label("Aktualisieren", systemImage: "arrow.clockwise")
                    }
                    .labelStyle(.iconOnly)
                    .disabled(model.apiKey.isEmpty || model.isLoadingHistory)
                }

                ToolbarItem(placement: .primaryAction) {
                    ToolbarDropShareView()
                }

                ToolbarItem(placement: .automatic) {
                    Button {
                        openSettings()
                    } label: {
                        Image(systemName: "lock.shield")
                    }
                    .help("Einstellungen")
                }
            }
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let record = model.selectedRecord {
                        RecordDetailView(record: record)
                    } else {
                        WelcomeDetailView {
                            openWindow(id: "composer")
                        } openDownloader: {
                            openWindow(id: "download")
                        }
                    }
                }
                .padding(24)
            }
            .navigationTitle(model.selectedRecord?.title ?? "Übersicht")
        }
        .task {
            await model.load()
        }
        .alert("Fehler", isPresented: errorBinding, presenting: model.presentedError) { _ in
            Button("OK") {
                model.presentedError = nil
            }
        } message: { message in
            Text(message)
        }
    }

    private var selectionBinding: Binding<UUID?> {
        Binding(
            get: { model.selectedRecordID },
            set: { model.selectedRecordID = $0 }
        )
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { model.presentedError != nil },
            set: { value in
                if !value {
                    model.presentedError = nil
                }
            }
        )
    }
}

private struct WelcomeDetailView: View {
    let openComposer: () -> Void
    let openDownloader: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Dateien und Texte sicher teilen")
                .font(.largeTitle.bold())

            Text("Nutze das separate Teilen-Fenster für manuelle Uploads, ziehe Dateien direkt auf die Toolbar für einen Sofort-Share oder lade ein bestehendes Secret über den Download-Flow herunter.")
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                Button("Teilen-Fenster öffnen", action: openComposer)
                    .buttonStyle(.borderedProminent)

                Button("Secret herunterladen", action: openDownloader)
                    .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(28)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

private struct ToolbarDropShareView: View {
    @Environment(ShareAppModel.self) private var model
    @State private var isTargeted = false

    var body: some View {
        Label("Dateien hier ablegen", systemImage: "tray.and.arrow.down")
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                isTargeted ? Color.accentColor.opacity(0.18) : Color(nsColor: .controlBackgroundColor),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .dropDestination(for: URL.self) { items, _ in
                model.quickShareDroppedFiles(items)
                return true
            } isTargeted: { targeted in
                isTargeted = targeted
            }
    }
}

private struct RecordRow: View {
    let record: ShareRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(record.title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Text(record.createdAt.formatted(date: .numeric, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                tag("TTL \(formattedTTL(record.ttl))")
                if record.passwordProtected {
                    tag("Passwort")
                }
                if !record.fileNames.isEmpty {
                    tag("\(record.fileNames.count) Dateien")
                }
            }

            Text(record.contentPreview)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(.vertical, 4)
    }

    private func tag(_ title: String) -> some View {
        Text(title)
            .font(.caption2)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Color(nsColor: .controlBackgroundColor), in: Capsule())
    }

    private func formattedTTL(_ ttl: Int) -> String {
        if let preset = TTLPreset.allCases.first(where: { $0.seconds == ttl }) {
            return preset.label
        }
        return "\(ttl)s"
    }
}

private struct AuditEntryRow: View {
    let entry: AuditLogEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(entry.type.displayName) • \(entry.secretId)")
                .font(.subheadline.weight(.medium))

            Text(entry.createdAt.formatted(date: .numeric, time: .shortened))
                .font(.caption)
                .foregroundStyle(.secondary)

            if let reason = entry.reason, !reason.isEmpty {
                Text(reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct RecordDetailView: View {
    @Environment(ShareAppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    let record: ShareRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            OverviewCard(record: record)

            GroupBox("Text") {
                if record.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("Für dieses Secret wurde kein Text gespeichert.")
                        .foregroundStyle(.secondary)
                } else {
                    MarkdownTextView(markdown: record.content)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            GroupBox("Zugriff") {
                VStack(alignment: .leading, spacing: 12) {
                    detailRow("Share-URL", value: model.routedShareURL(for: record.response).absoluteString)
                    detailRow("Delete-URL", value: model.routedDeleteURL(for: record.response).absoluteString)
                    detailRow("Secret-ID", value: record.response.id)
                    detailRow("Share-Token", value: record.response.shareToken)
                    detailRow("Delete-Token", value: record.response.deleteToken)
                    detailRow("Passwort", value: record.password ?? "Nicht gesetzt")

                    HStack {
                        Button("Share-URL kopieren") {
                            copyToPasteboard(model.routedShareURL(for: record.response).absoluteString)
                        }
                        .buttonStyle(.bordered)

                        Button("Delete-URL kopieren") {
                            copyToPasteboard(model.routedDeleteURL(for: record.response).absoluteString)
                        }
                        .buttonStyle(.bordered)

                        Button("Abruf vorbereiten") {
                            model.prepareDownloadDraft(from: record.response)
                            openWindow(id: "download")
                        }
                        .buttonStyle(.borderedProminent)

                        Button("History nachladen") {
                            Task {
                                await model.refreshRemoteHistory(secretId: record.response.id)
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(model.apiKey.isEmpty || model.isLoadingHistory)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            GroupBox("Attachments") {
                if record.response.attachments.isEmpty {
                    Text("Keine Attachment-Metadaten vom Server zurückgegeben.")
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(record.response.attachments) { attachment in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(attachment.filename ?? attachment.id)
                                    .font(.headline)
                                Text("ID: \(attachment.id)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if let url = model.routedAttachmentURL(for: attachment) {
                                    Text(url.absoluteString)
                                        .font(.caption2.monospaced())
                                        .textSelection(.enabled)
                                }
                                if let checksum = attachment.sha512 {
                                    Text(checksum)
                                        .font(.caption2.monospaced())
                                        .textSelection(.enabled)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }

            GroupBox("Lokale History") {
                if record.auditHistory.isEmpty {
                    Text("Noch keine nachgeladene History für dieses Secret gespeichert.")
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(record.auditHistory) { entry in
                            AuditEntryRow(entry: entry)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
        }
    }

    private func detailRow(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func formattedTTL(_ ttl: Int) -> String {
        if let preset = TTLPreset.allCases.first(where: { $0.seconds == ttl }) {
            return preset.label
        }
        return "\(ttl) Sekunden"
    }

    private func copyToPasteboard(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }
}

private struct OverviewCard: View {
    let record: ShareRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(record.title)
                .font(.title2.bold())

            HStack(spacing: 12) {
                metric("Erstellt", record.createdAt.formatted(date: .abbreviated, time: .shortened))
                metric("Ablauf", record.response.expiresAt.formatted(date: .abbreviated, time: .shortened))
                metric("TTL", formattedTTL(record.ttl))
            }

            HStack(spacing: 12) {
                metric("Text", record.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Nein" : "Ja")
                metric("Dateien", "\(record.fileNames.count)")
                metric("Passwort", record.passwordProtected ? "Ja" : "Nein")
                metric("One-Time", record.oneTime ? "Ja" : "Nein")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.body.weight(.medium))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func formattedTTL(_ ttl: Int) -> String {
        if let preset = TTLPreset.allCases.first(where: { $0.seconds == ttl }) {
            return preset.label
        }
        return "\(ttl)s"
    }
}

private struct MarkdownTextView: View {
    let markdown: String

    var body: some View {
        if let attributed = try? AttributedString(
            markdown: markdown,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .full)
        ) {
            Text(attributed)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        } else {
            Text(markdown)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
    }
}

#Preview {
    ContentView()
        .environment(ShareAppModel())
}
