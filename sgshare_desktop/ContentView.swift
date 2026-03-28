import AppKit
import SwiftUI

struct ContentView: View {
    @Environment(ShareAppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @State private var showingStatusOverview = false

    var body: some View {
        NavigationSplitView {
            List(selection: selectionBinding) {
                Section("Übersicht") {
                    Button {
                        showingStatusOverview = true
                        model.selectedRecordID = nil
                    } label: {
                        Label("Status", systemImage: "chart.bar.doc.horizontal")
                    }
                    .buttonStyle(.plain)
                }

                Section("Verlauf") {
                    if model.records.isEmpty {
                        ContentUnavailableView(
                            "Noch keine Shares",
                            systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90",
                            description: Text("Erstelle ein neues Secret oder lade ein bestehendes Secret herunter.")
                        )
                        .frame(maxWidth: .infinity, minHeight: 180)
                        .listRowInsets(EdgeInsets())
                    } else {
                        ForEach(model.records) { record in
                            RecordRow(record: record)
                                .tag(record.id)
                                .contextMenu {
                                    Button("Eintrag löschen", role: .destructive) {
                                        model.deleteRecord(recordID: record.id)
                                    }
                                }
                        }
                    }
                }
            }
            .navigationTitle("sgShare")
            .toolbar {
                ToolbarItemGroup {
                    Button("Erstellen") {
                        openWindow(id: "composer")
                    }

                    Button("Abrufen") {
                        openWindow(id: "download")
                    }

                    Button {
                        Task {
                            await model.syncLocalHistoryWithServer()
                        }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(model.apiKey.isEmpty || model.isLoadingHistory)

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
                    if showingStatusOverview {
                        StatusOverviewView()
                    } else if let record = model.selectedRecord {
                        RecordDetailView(record: record)
                    } else {
                        WelcomeDetailView(
                            openComposer: { openWindow(id: "composer") },
                            openDownloader: { openWindow(id: "download") },
                            openStatus: { showingStatusOverview = true }
                        )
                    }
                }
                .padding(24)
            }
            .navigationTitle(detailTitle)
        }
        .task {
            await model.load()
        }
        .onChange(of: model.selectedRecordID) {
            if model.selectedRecordID != nil {
                showingStatusOverview = false
            }
        }
        .alert("Fehler", isPresented: errorBinding, presenting: model.presentedError) { _ in
            Button("OK") {
                model.presentedError = nil
            }
        } message: { message in
            Text(message)
        }
    }

    private var detailTitle: String {
        if showingStatusOverview {
            return "Status"
        }
        return model.selectedRecord?.title ?? "Übersicht"
    }

    private var selectionBinding: Binding<UUID?> {
        Binding(
            get: { model.selectedRecordID },
            set: {
                showingStatusOverview = false
                model.selectedRecordID = $0
            }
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
    @Environment(ShareAppModel.self) private var model

    let openComposer: () -> Void
    let openDownloader: () -> Void
    let openStatus: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Dateien und Texte sicher teilen")
                .font(.largeTitle.bold())

            Text("Erstelle neue Secrets, lade bestehende Inhalte herunter und prüfe den lokalen Verlauf direkt in der App.")
                .foregroundStyle(.secondary)

            GroupBox("Status") {
                VStack(alignment: .leading, spacing: 8) {
                    Text(model.historySummary)
                    Text("History-Status: \(model.lastHistorySyncStatus)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 12) {
                Button("Neues Secret", action: openComposer)
                    .buttonStyle(.borderedProminent)

                Button("Secret abrufen", action: openDownloader)
                    .buttonStyle(.bordered)

                Button("Status ansehen", action: openStatus)
                    .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
                rowTag(formattedTTL(record.ttl))

                if record.passwordProtected {
                    rowTag("Passwort")
                }

                if !record.fileNames.isEmpty {
                    rowTag("\(record.fileNames.count) Dateien")
                }
            }

            Text(record.contentPreview)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(.vertical, 4)
    }

    private func rowTag(_ value: String) -> some View {
        Text(value)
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

private struct RecordDetailView: View {
    @Environment(ShareAppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    let record: ShareRecord
    @State private var revealShareToken = false
    @State private var revealDeleteToken = false
    @State private var revealPassword = false
    @State private var copyFeedback: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            OverviewCard(record: record)

            GroupBox("Text") {
                if record.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("Für dieses Secret wurde kein Text gespeichert.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    MarkdownTextView(markdown: record.content)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            GroupBox("Zugriff") {
                VStack(alignment: .leading, spacing: 12) {
                    detailRow(
                        "Share-URL",
                        value: model.routedShareURL(for: record.response).absoluteString,
                        copyValue: model.routedShareURL(for: record.response).absoluteString,
                        copyMessage: "Share-URL kopiert"
                    )
                    detailRow(
                        "Delete-URL",
                        value: model.routedDeleteURL(for: record.response).absoluteString,
                        copyValue: model.routedDeleteURL(for: record.response).absoluteString,
                        copyMessage: "Delete-URL kopiert"
                    )
                    detailRow(
                        "Secret-ID",
                        value: record.response.id,
                        copyValue: record.response.id,
                        copyMessage: "Secret-ID kopiert"
                    )
                    tokenRow(
                        "Share-Token",
                        value: record.response.shareToken,
                        isRevealed: revealShareToken,
                        onToggleReveal: { revealShareToken.toggle() },
                        onCopy: { copyWithFeedback(record.response.shareToken, message: "Share-Token kopiert") }
                    )
                    tokenRow(
                        "Delete-Token",
                        value: record.response.deleteToken,
                        isRevealed: revealDeleteToken,
                        onToggleReveal: { revealDeleteToken.toggle() },
                        onCopy: { copyWithFeedback(record.response.deleteToken, message: "Delete-Token kopiert") }
                    )
                    passwordRow

                    HStack(spacing: 12) {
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

                    if let copyFeedback {
                        Text(copyFeedback)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            GroupBox("Anhänge") {
                if record.response.attachments.isEmpty {
                    Text("Keine Attachment-Metadaten vom Server zurückgegeben.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(record.response.attachments) { attachment in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(attachment.filename ?? attachment.id)
                                    .font(.headline)

                                Text("ID: \(attachment.id)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                if let checksum = attachment.sha512 {
                                    Text("SHA-512: \(checksum)")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            GroupBox("History") {
                VStack(alignment: .leading, spacing: 10) {
                    if record.auditHistory.isEmpty {
                        Text("Noch keine nachgeladene History für dieses Secret gespeichert.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(record.auditHistory) { entry in
                            AuditEntryRow(entry: entry)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var passwordRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Passwort")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Text(displayedPassword)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)

                if record.password != nil {
                    Button(revealPassword ? "Ausblenden" : "Anzeigen") {
                        revealPassword.toggle()
                    }
                    .buttonStyle(.bordered)

                    copyButton {
                        if let password = record.password {
                            copyWithFeedback(password, message: "Passwort kopiert")
                        }
                    }
                }
            }
        }
    }

    private var displayedPassword: String {
        guard let password = record.password, !password.isEmpty else {
            return "Nicht gesetzt"
        }
        return revealPassword ? password : String(repeating: "•", count: max(8, password.count))
    }

    private func detailRow(
        _ title: String,
        value: String,
        copyValue: String? = nil,
        copyMessage: String? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Text(value)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)

                if let copyValue, !copyValue.isEmpty {
                    copyButton {
                        copyWithFeedback(copyValue, message: copyMessage ?? "Kopiert")
                    }
                }
            }
        }
    }

    private func tokenRow(
        _ title: String,
        value: String,
        isRevealed: Bool,
        onToggleReveal: @escaping () -> Void,
        onCopy: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Text(isRevealed ? value : maskedToken(value))
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)

                Button(isRevealed ? "Ausblenden" : "Anzeigen", action: onToggleReveal)
                    .buttonStyle(.bordered)

                copyButton(action: onCopy)
            }
        }
    }

    private func copyButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "doc.on.doc")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private func maskedToken(_ value: String) -> String {
        guard value.count > 4 else { return String(repeating: "•", count: max(1, value.count)) }
        return "\(value.prefix(2))\(String(repeating: "•", count: max(6, value.count - 4)))\(value.suffix(2))"
    }

    private func copyWithFeedback(_ string: String, message: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
        copyFeedback = message

        Task {
            try? await Task.sleep(for: .seconds(2))
            if copyFeedback == message {
                copyFeedback = nil
            }
        }
    }
}

private struct AuditEntryRow: View {
    let entry: AuditLogEntry

    var body: some View {
        HStack {
            Text(entry.type.displayName)
                .font(.subheadline.weight(.medium))
            Spacer()
            Text(entry.createdAt.formatted(date: .numeric, time: .shortened))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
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
