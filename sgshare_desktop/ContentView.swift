import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(ShareAppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @State private var showingStatusOverview = false
    @State private var didApplyInitialViewSelection = false
    @State private var searchText = ""
    @State private var pendingLocalDeleteRecord: ShareRecord?
    private let statusSelectionID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    var body: some View {
        NavigationSplitView {
            List(selection: selectionBinding) {
                Section {
                    StatusRow()
                        .tag(statusSelectionID)
                } header: {
                    Text("Übersicht")
                } footer: {
                    Text(model.historySummary)
                }

                Section("Verlauf") {
                    if model.records.isEmpty {
                        EmptyHistoryRow()
                    } else {
                        SidebarRecordRows(
                            records: filteredRecords,
                            requestDeleteRecord: { record in
                                pendingLocalDeleteRecord = record
                            }
                        )
                    }
                }
            }
            .listStyle(.sidebar)
            .searchable(text: $searchText, placement: .sidebar, prompt: "Suchen")
            .navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 360)
            .navigationTitle("sgShare")
            .toolbar {
                MainToolbar(
                    model: model,
                    openComposer: { openWindow(id: "composer") },
                    openDownloader: { openWindow(id: "download") },
                    openSettings: { openSettings() }
                )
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
        .navigationSplitViewStyle(.balanced)
        .task {
            let shouldOpenComposer = await model.load()

            guard !didApplyInitialViewSelection else { return }
            didApplyInitialViewSelection = true
            showingStatusOverview = true
            model.selectedRecordID = nil

            if shouldOpenComposer {
                AppWindowRouter.shared.open(windowID: "composer")
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if model.importPendingComposeDraft() {
                AppWindowRouter.shared.open(windowID: "composer")
            }
        }
        .onChange(of: model.selectedRecordID) {
            if model.selectedRecordID != nil {
                showingStatusOverview = false
            }
        }
        .alert("Fehler", isPresented: errorBinding, presenting: model.presentedError) { _ in
            Button("Schließen") {
                model.presentedError = nil
            }
        } message: { message in
            Text(message)
        }
        .confirmationDialog(
            "Eintrag dauerhaft löschen?",
            isPresented: localDeleteDialogBinding,
            titleVisibility: .visible,
            presenting: pendingLocalDeleteRecord
        ) { record in
            Button("Jetzt löschen", role: .destructive) {
                model.deleteRecord(recordID: record.id)
                pendingLocalDeleteRecord = nil
            }
            Button("Abbrechen", role: .cancel) {
                pendingLocalDeleteRecord = nil
            }
        } message: { record in
            Text("Der lokale Verlaufseintrag „\(record.title)“ wird entfernt. Dieser Schritt kann nicht rückgängig gemacht werden.")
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
            get: {
                if showingStatusOverview {
                    return statusSelectionID
                }
                return model.selectedRecordID
            },
            set: { newValue in
                if newValue == statusSelectionID {
                    showingStatusOverview = true
                    model.selectedRecordID = nil
                } else {
                    showingStatusOverview = false
                    model.selectedRecordID = newValue
                }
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

    private var localDeleteDialogBinding: Binding<Bool> {
        Binding(
            get: { pendingLocalDeleteRecord != nil },
            set: { value in
                if !value {
                    pendingLocalDeleteRecord = nil
                }
            }
        )
    }

    private var filteredRecords: [ShareRecord] {
        let trimmedQuery = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else { return model.records }

        return model.records.filter { record in
            let haystacks = [
                record.title,
                record.contentPreview,
                record.fileNames.joined(separator: " "),
                record.status.label
            ]

            return haystacks.contains { value in
                value.localizedCaseInsensitiveContains(trimmedQuery)
            }
        }
    }
}

private struct MainToolbar: ToolbarContent {
    let model: ShareAppModel
    let openComposer: () -> Void
    let openDownloader: () -> Void
    let openSettings: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button(action: openComposer) {
                Image(systemName: "square.and.pencil")
            }
            .help("Neues Secret erstellen")
        }

        ToolbarItemGroup(placement: .automatic) {
            Button(action: openDownloader) {
                Image(systemName: "arrow.down.circle")
            }
            .help("Secret abrufen")

            Button {
                Task {
                    await model.syncLocalHistoryWithServer()
                }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .disabled(model.apiKey.isEmpty || model.isLoadingHistory)
            .help(syncButtonHelpText)
        }

        ToolbarItem(placement: .automatic) {
            Button(action: openSettings) {
                Image(systemName: "gearshape")
            }
            .help("Einstellungen")
        }
    }

    private var syncButtonHelpText: String {
        if model.isLoadingHistory {
            return "Synchronisierung läuft bereits."
        }
        if model.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "API-Key fehlt. Bitte in den Einstellungen hinterlegen."
        }
        return "History synchronisieren"
    }
}

private struct EmptyHistoryRow: View {
    var body: some View {
        ContentUnavailableView(
            "Noch keine Shares",
            systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90",
            description: Text("Erstelle ein neues Secret oder lade ein bestehendes Secret herunter.")
        )
        .frame(maxWidth: .infinity, minHeight: 180)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
    }
}

private struct SidebarRecordRows: View {
    let records: [ShareRecord]
    let requestDeleteRecord: (ShareRecord) -> Void

    var body: some View {
        ForEach(records) { record in
            RecordRow(record: record)
                .tag(record.id)
                .contextMenu {
                    Button("Eintrag löschen", role: .destructive) {
                        requestDeleteRecord(record)
                    }
                }
        }
    }
}

private struct WelcomeDetailView: View {
    @Environment(ShareAppModel.self) private var model

    let openComposer: () -> Void
    let openDownloader: () -> Void
    let openStatus: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            PageHeader(
                title: "Dateien und Texte sicher teilen",
                subtitle: "Erstelle neue Secrets, lade bestehende Inhalte herunter und prüfe den lokalen Verlauf direkt in der App."
            )

            SectionCard("Status", systemImage: "chart.bar.doc.horizontal") {
                VStack(alignment: .leading, spacing: 8) {
                    Text(model.historySummary)
                    SubtleNote(text: "History-Status: \(model.lastHistorySyncStatus)")
                }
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

private struct StatusRow: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "chart.bar.doc.horizontal")
                .foregroundStyle(.secondary)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 2) {
                Text("Status")
                    .font(.body.weight(.medium))
                    .lineLimit(1)

                Text("Übersicht und Statusverteilung")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 3)
    }
}

private struct RecordRow: View {
    let record: ShareRecord

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: record.status.sidebarSymbol)
                .foregroundStyle(record.status.sidebarColor)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(record.title)
                        .font(.body.weight(.medium))
                        .lineLimit(1)

                    Spacer(minLength: 8)

                    Text(record.createdAt.formatted(date: .numeric, time: .shortened))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Text(sidebarMetadata)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 3)
    }

    private var sidebarMetadata: String {
        var parts = [record.status.label, formattedTTL(record.ttl)]

        if record.passwordProtected {
            parts.append("Passwort")
        }

        if !record.fileNames.isEmpty {
            parts.append("\(record.fileNames.count) Datei\(record.fileNames.count == 1 ? "" : "en")")
        }

        return parts.joined(separator: "  •  ")
    }

    private func formattedTTL(_ ttl: Int) -> String {
        if let preset = TTLPreset.allCases.first(where: { $0.seconds == ttl }) {
            return preset.label
        }
        return "\(ttl)s"
    }
}

private extension ShareRecordStatus {
    var sidebarSymbol: String {
        switch self {
        case .created:
            "checkmark.circle"
        case .revealed:
            "eye"
        case .downloaded:
            "arrow.down.circle"
        case .deletedManual:
            "trash"
        case .deletedOneTime:
            "timer"
        case .deletedExpired:
            "clock.badge.xmark"
        }
    }

    var sidebarColor: Color {
        switch self {
        case .created:
            .green
        case .revealed, .downloaded:
            .orange
        case .deletedManual, .deletedOneTime, .deletedExpired:
            .red
        }
    }
}

private struct RecordDetailView: View {
    @Environment(ShareAppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    let record: ShareRecord
    @State private var revealSecretID = false
    @State private var revealShareToken = false
    @State private var revealDeleteToken = false
    @State private var revealPassword = false
    @State private var presentedAttachmentInfoID: String?
    @State private var copyFeedback: String?
    @State private var isConfirmingRemoteDelete = false
    @State private var isExportingMarkdown = false
    @State private var exportDocument = MarkdownExportDocument(text: "")

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            OverviewCard(record: record)

            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 20) {
                    DetailCard("Aktionen", systemImage: "bolt.horizontal.circle") {
                        VStack(alignment: .leading, spacing: 12) {
                            actionSummaryRow(
                                title: "Teilen",
                                subtitle: "Versendet einen formatierten Hinweis mit Link, One-Time, Passwortschutz und TTL."
                            )
                            actionSummaryRow(
                                title: "Export",
                                subtitle: "Speichert die aktuelle Detailansicht als Markdown-Datei."
                            )

                            Divider()

                            HStack(spacing: 12) {
                                Button("Abruf vorbereiten") {
                                    model.prepareDownloadDraft(from: record.response)
                                    openWindow(id: "download")
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(record.status.isDeleted)
                                .help(prepareDownloadButtonHelpText)

                                ShareLink(
                                    item: shareMessage,
                                    subject: Text("sgShare: \(record.title)"),
                                    message: Text("Secret-Link teilen")
                                ) {
                                    Label("Teilen", systemImage: "square.and.arrow.up")
                                }
                                .disabled(record.status.isDeleted)
                                .help(shareButtonHelpText)

                                Button("Export") {
                                    exportMarkdown()
                                }
                                .buttonStyle(.bordered)

                                Button("Secret manuell löschen", role: .destructive) {
                                    isConfirmingRemoteDelete = true
                                }
                                .buttonStyle(.bordered)
                                .disabled(model.apiKey.isEmpty || model.isDeletingSecret || record.status.isDeleted || !canDeleteInCurrentSession)
                                .help(deleteButtonHelpText)

                                if model.isDeletingSecret {
                                    ProgressView()
                                        .controlSize(.small)
                                }
                            }

                            if record.status.isDeleted {
                                inlineNote("Dieses Secret ist bereits gelöscht. Abruf und Teilen sind deaktiviert.")
                            } else if !canDeleteInCurrentSession {
                                inlineNote("Für dieses Secret ist lokal kein Delete-Token verfügbar.")
                            }

                            if let copyFeedback {
                                inlineNote(copyFeedback)
                            }
                        }
                    }

                    DetailCard("Inhalt", systemImage: "text.alignleft") {
                        if record.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text("Für dieses Secret wurde kein Text gespeichert.")
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            MarkdownTextView(markdown: record.content)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }

                    DetailCard("Aktivität", systemImage: "clock.arrow.circlepath") {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Button("History nachladen") {
                                    Task {
                                        await model.refreshRemoteHistory(secretId: record.response.id)
                                    }
                                }
                                .buttonStyle(.bordered)
                                .disabled(model.apiKey.isEmpty || model.isLoadingHistory || record.status.isDeleted)
                                .help(refreshHistoryButtonHelpText)

                                if model.isLoadingHistory {
                                    ProgressView()
                                        .controlSize(.small)
                                }
                            }

                            if record.auditHistory.isEmpty {
                                Text("Noch keine nachgeladene History für dieses Secret gespeichert.")
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(record.auditHistory) { entry in
                                    AuditEntryRow(entry: entry)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 20) {
                    DetailCard("Schlüssel", systemImage: "key.horizontal") {
                        VStack(alignment: .leading, spacing: 12) {
                            tokenRow(
                                "Secret-ID",
                                value: record.response.id,
                                isRevealed: revealSecretID,
                                onToggleReveal: { revealSecretID.toggle() },
                                onCopy: { copyWithFeedback(record.response.id, message: "Secret-ID kopiert") }
                            )
                            tokenRow(
                                "Share-Token",
                                value: record.response.shareToken,
                                isRevealed: revealShareToken,
                                onToggleReveal: { revealShareToken.toggle() },
                                onCopy: { copyWithFeedback(record.response.shareToken, message: "Share-Token kopiert") }
                            )
                            if let deleteToken = record.response.deleteToken, !deleteToken.isEmpty {
                                tokenRow(
                                    "Delete-Token",
                                    value: deleteToken,
                                    isRevealed: revealDeleteToken,
                                    onToggleReveal: { revealDeleteToken.toggle() },
                                    onCopy: { copyWithFeedback(deleteToken, message: "Delete-Token kopiert") }
                                )
                            } else {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Delete-Token")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text("Für diesen Eintrag aktuell nicht verfügbar.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            passwordRow
                        }
                    }

                    DetailCard("Anhänge", systemImage: "paperclip") {
                        if record.response.attachments.isEmpty {
                            Text("Keine Attachment-Metadaten vom Server zurückgegeben.")
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(record.response.attachments) { attachment in
                                    attachmentRow(attachment)
                                }
                            }
                        }
                    }
                }
                .frame(width: 320)
            }
        }
        .confirmationDialog(
            "Secret dauerhaft löschen?",
            isPresented: $isConfirmingRemoteDelete,
            titleVisibility: .visible
        ) {
            Button("Jetzt löschen", role: .destructive) {
                Task {
                    let didDelete = await model.deleteSecretOnServer(recordID: record.id)
                    if didDelete {
                        copyFeedback = "Secret wurde serverseitig gelöscht."
                    }
                }
            }

            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Das Secret wird sofort über die API gelöscht und ist danach nicht mehr abrufbar.")
        }
        .fileExporter(
            isPresented: $isExportingMarkdown,
            document: exportDocument,
            contentType: .plainText,
            defaultFilename: exportFileBaseName
        ) { result in
            switch result {
            case .success(let url):
                copyFeedback = "Exportiert nach \(url.lastPathComponent)"
            case .failure(let error):
                model.presentedError = error.localizedDescription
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

    private var shareMessage: String {
        let shareURL = model.routedShareURL(for: record.response).absoluteString
        let passwordInfo = record.passwordProtected ? "Ja" : "Nein"
        let oneTimeInfo = record.oneTime ? "Ja" : "Nein"
        let ttlInfo = formattedTTL(record.ttl)

        return [
            "# \(record.title)",
            "",
            "- Open-Link: \(shareURL)",
            "- One-Time: \(oneTimeInfo)",
            "- Passwortschutz: \(passwordInfo)",
            "- TTL: \(ttlInfo)"
        ].joined(separator: "\n")
    }

    private var canDeleteInCurrentSession: Bool {
        if let deleteToken = record.response.deleteToken {
            return !deleteToken.isEmpty
        }
        return false
    }

    private var deletedRecordReason: String {
        "Nicht verfügbar bei Status „\(record.status.label)“."
    }

    private var prepareDownloadButtonHelpText: String {
        if record.status.isDeleted {
            return deletedRecordReason
        }
        return "Download-Fenster mit Secret-ID und Share-Token öffnen."
    }

    private var shareButtonHelpText: String {
        if record.status.isDeleted {
            return deletedRecordReason
        }
        return "Secret-Link als Nachricht teilen."
    }

    private var deleteButtonHelpText: String {
        if model.isDeletingSecret {
            return "Löschvorgang läuft bereits."
        }
        if model.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "API-Key fehlt. Bitte in den Einstellungen hinterlegen."
        }
        if record.status.isDeleted {
            return deletedRecordReason
        }
        if !canDeleteInCurrentSession {
            return "Für dieses Secret ist lokal kein Delete-Token verfügbar."
        }
        return "Secret serverseitig mit Delete-Token löschen."
    }

    private var refreshHistoryButtonHelpText: String {
        if model.isLoadingHistory {
            return "History wird bereits geladen."
        }
        if model.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "API-Key fehlt. Bitte in den Einstellungen hinterlegen."
        }
        if record.status.isDeleted {
            return deletedRecordReason
        }
        return "History für dieses Secret vom Server nachladen."
    }

    private var markdownExport: String {
        let attachmentLines = record.response.attachments.isEmpty
            ? ["- none"]
            : record.response.attachments.map { attachment in
                let details = attachmentSecondaryText(for: attachment) ?? "no metadata"
                return "- name: \(attachment.filename ?? "Unnamed attachment") | id: \(attachment.id) | details: \(details)"
            }

        let historyLines = record.auditHistory.isEmpty
            ? ["- none"]
            : record.auditHistory.map { entry in
                "- type: \(entry.type.displayName) | created_at: \(entry.createdAt.formatted(date: .abbreviated, time: .shortened))"
            }

        let lines = [
            "# Secret Detail Export",
            "",
            "## Metadata",
            "- title: \(record.title)",
            "- status: \(record.status.label)",
            "- created_at: \(record.createdAt.formatted(date: .abbreviated, time: .shortened))",
            "- expires_at: \(record.response.expiresAt.formatted(date: .abbreviated, time: .shortened))",
            "- ttl: \(formattedTTL(record.ttl))",
            "- one_time: \(record.oneTime ? "true" : "false")",
            "- password_protected: \(record.passwordProtected ? "true" : "false")",
            "- file_count: \(record.fileNames.count)",
            "- secret_id: \(record.response.id)",
            "- share_available: true",
            "- destructive_credentials_persisted: \(record.response.deleteToken == nil ? "false" : "true")",
            "- password_persisted_locally: \(record.password == nil ? "false" : "true")",
            "",
            "## Links",
            "- open_link: \(model.routedShareURL(for: record.response).absoluteString)",
            "- delete_link: \(record.response.deleteURL == nil ? "_unavailable_" : model.routedDeleteURL(for: record.response).absoluteString)",
            "",
            "## Secrets",
            "- share_token: \(record.response.shareToken)",
            "- delete_token: \(record.response.deleteToken ?? "_unavailable_")",
            "",
            "## Content",
            record.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "_empty_" : record.content,
            "",
            "## Attachments"
        ] + attachmentLines + [
            "",
            "## History"
        ] + historyLines

        return lines.joined(separator: "\n")
    }

    private func actionSummaryRow(title: String, subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 12)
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

    private func attachmentInfoBinding(for attachmentID: String) -> Binding<Bool> {
        Binding(
            get: { presentedAttachmentInfoID == attachmentID },
            set: { newValue in
                presentedAttachmentInfoID = newValue ? attachmentID : nil
            }
        )
    }

    private func attachmentRow(_ attachment: AttachmentMetadata) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "doc")
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)

            VStack(alignment: .leading, spacing: 4) {
                Text(attachment.filename ?? "Unbenanntes Attachment")
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)

                if let secondary = attachmentSecondaryText(for: attachment) {
                    Text(secondary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Button {
                presentedAttachmentInfoID = attachment.id
            } label: {
                Image(systemName: "info.circle")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("ID und SHA anzeigen")
            .popover(isPresented: attachmentInfoBinding(for: attachment.id), arrowEdge: .top) {
                attachmentInfoPopover(for: attachment)
            }
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func inlineNote(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private func attachmentInfoPopover(for attachment: AttachmentMetadata) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(attachment.filename ?? "Attachment")
                .font(.headline)
                .lineLimit(2)

            attachmentMetaLine(
                title: "ID",
                value: attachment.id,
                copyValue: attachment.id,
                copyMessage: "Attachment-ID kopiert"
            )

            attachmentMetaLine(
                title: "SHA-512",
                value: attachment.sha512 ?? "Nicht vorhanden",
                copyValue: attachment.sha512,
                copyMessage: "Checksumme kopiert"
            )
        }
        .padding(14)
        .frame(width: 420, alignment: .leading)
    }

    private func attachmentMetaLine(title: String, value: String, copyValue: String?, copyMessage: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(value)
                    .font(.caption2.monospaced())
                    .textSelection(.enabled)
                    .lineLimit(3)

                if let copyValue, !copyValue.isEmpty {
                    copyButton {
                        copyWithFeedback(copyValue, message: copyMessage)
                    }
                }
            }
        }
    }

    private func attachmentSecondaryText(for attachment: AttachmentMetadata) -> String? {
        var segments: [String] = []

        if let mimeType = attachment.mimeType, !mimeType.isEmpty {
            segments.append(mimeType)
        }

        if let size = attachment.size, size > 0 {
            let readableSize = ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
            segments.append(readableSize)
        }

        return segments.isEmpty ? nil : segments.joined(separator: " • ")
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

    private func exportMarkdown() {
        exportDocument = MarkdownExportDocument(text: markdownExport)
        isExportingMarkdown = true
    }

    private var exportFileBaseName: String {
        let sanitized = record.title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
        let base = sanitized.isEmpty ? record.response.id : sanitized
        return base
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
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbolName)
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.type.displayName)
                    .font(.subheadline.weight(.medium))
                Text(entry.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(.vertical, 2)
    }

    private var symbolName: String {
        switch entry.type {
        case .create: "plus.circle"
        case .reveal: "eye"
        case .delete: "trash"
        case .download: "arrow.down.circle"
        }
    }
}

private struct OverviewCard: View {
    let record: ShareRecord

    var body: some View {
        SectionCard("Übersicht", systemImage: "doc.text") {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(record.title)
                            .font(.largeTitle.weight(.semibold))

                        HStack(spacing: 8) {
                            statusBadge
                            summaryPill(text: formattedTTL(record.ttl), systemImage: "timer")
                            if record.passwordProtected {
                                summaryPill(text: "Passwort", systemImage: "key")
                            }
                            if !record.fileNames.isEmpty {
                                summaryPill(text: "\(record.fileNames.count) Dateien", systemImage: "paperclip")
                            }
                        }
                    }

                    Spacer()
                }

                MetricStrip {
                    metric("Erstellt", record.createdAt.formatted(date: .abbreviated, time: .shortened))
                    metric("Ablauf", record.response.expiresAt.formatted(date: .abbreviated, time: .shortened))
                    metric("Text", record.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Nein" : "Ja")
                    metric("One-Time", record.oneTime ? "Ja" : "Nein")
                }
            }
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        MetricItem(title: title, value: value)
    }

    private var statusBadge: some View {
        Text(record.status.label)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .foregroundStyle(record.status.accentColor)
            .background(record.status.accentColor.opacity(0.15), in: Capsule())
    }

    private func summaryPill(text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .font(.caption)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color(nsColor: .controlBackgroundColor), in: Capsule())
    }

    private func formattedTTL(_ ttl: Int) -> String {
        if let preset = TTLPreset.allCases.first(where: { $0.seconds == ttl }) {
            return preset.label
        }
        return "\(ttl)s"
    }
}

private struct DetailCard<Content: View>: View {
    let title: String
    let systemImage: String
    let content: Content

    init(_ title: String, systemImage: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.systemImage = systemImage
        self.content = content()
    }

    var body: some View {
        SectionCard(title, systemImage: systemImage) {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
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

private struct MarkdownExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }

    var text: String

    init(text: String) {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
              let text = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.text = text
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let data = Data(text.utf8)
        return .init(regularFileWithContents: data)
    }
}

private extension ShareRecordStatus {
    var accentColor: Color {
        switch self {
        case .created:
            .green
        case .revealed, .downloaded:
            .orange
        case .deletedManual, .deletedOneTime, .deletedExpired:
            .red
        }
    }
}

#Preview {
    ContentView()
        .environment(ShareAppModel())
}
