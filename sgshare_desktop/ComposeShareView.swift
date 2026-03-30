import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ComposeShareView: View {
    @Environment(ShareAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var isImportingFiles = false
    @State private var isDropTargeted = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                overviewStrip

                SectionCard("Inhalt", systemImage: "text.alignleft") {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Titel")
                                .font(.headline)

                            TextField("Optional, für den Verlauf", text: titleBinding)
                                .textFieldStyle(.roundedBorder)

                            Text("Wenn leer, wird automatisch ein Titel aus Inhalt oder Dateiname erzeugt.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        editor
                    }
                }

                SectionCard("Optionen", systemImage: "slider.horizontal.3") {
                    VStack(alignment: .leading, spacing: 12) {
                        LabeledContent("Ablauf") {
                            Picker("Ablauf", selection: ttlBinding) {
                                ForEach(TTLPreset.allCases) { preset in
                                    Text(preset.label).tag(preset)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .frame(maxWidth: 180, alignment: .leading)
                        }

                        LabeledContent("Passwort") {
                            SecureField("Optional", text: passwordBinding)
                                .textFieldStyle(.roundedBorder)
                        }

                        Toggle("Nach erstem Abruf löschen", isOn: oneTimeBinding)
                        Text(oneTimeStateHint)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                SectionCard("Anhänge", systemImage: "paperclip") {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Dateien per Drag & Drop", systemImage: "tray.and.arrow.down")
                                .font(.subheadline.weight(.medium))

                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(
                                    isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.35),
                                    style: StrokeStyle(lineWidth: 1.5, dash: [6])
                                )
                                .background(
                                    (isDropTargeted ? Color.accentColor.opacity(0.12) : Color.clear),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                                .frame(minHeight: 92)
                                .overlay {
                                    VStack(spacing: 6) {
                                        Image(systemName: "doc.badge.plus")
                                            .font(.title3)
                                            .foregroundStyle(.secondary)

                                        Text("Dateien hier ablegen")
                                            .font(.subheadline)

                                        Text("Alternativ über den Button auswählen")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.horizontal, 8)
                                }
                                .dropDestination(for: URL.self) { urls, _ in
                                    let fileURLs = urls.filter { $0.isFileURL }
                                    guard !fileURLs.isEmpty else { return false }
                                    model.addDraftFiles(fileURLs)
                                    return true
                                } isTargeted: { targeted in
                                    isDropTargeted = targeted
                                }
                        }

                        HStack {
                            Text(fileSummary)
                                .foregroundStyle(model.draft.selectedFiles.isEmpty ? .secondary : .primary)

                            Spacer()

                            if !model.draft.selectedFiles.isEmpty {
                                Button("Alle entfernen") {
                                    model.draft.selectedFiles.removeAll()
                                }
                                .buttonStyle(.bordered)
                                .tint(.red)
                            }

                            Button("Dateien auswählen") {
                                isImportingFiles = true
                            }
                            .buttonStyle(.bordered)
                        }

                        if !model.draft.selectedFiles.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(model.draft.selectedFiles, id: \.self) { url in
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Label(url.lastPathComponent, systemImage: "doc")
                                                .lineLimit(1)

                                            Text(fileSizeLabel(for: url))
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Button("Entfernen") {
                                            model.removeDraftFile(url)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                }

                SectionCard("Zusammenfassung", systemImage: "checklist") {
                    VStack(alignment: .leading, spacing: 8) {
                        summaryRow("Titel", value: model.draft.normalizedTitle)
                        summaryRow("Ablauf", value: model.draft.ttlPreset.label)
                        summaryRow("Inhalt", value: model.draft.trimmedContent.isEmpty ? "Kein Text" : "\(model.draft.trimmedContent.count) Zeichen")
                        summaryRow("Dateien", value: "\(model.draft.selectedFiles.count)")
                    }
                }

                footer
            }
            .padding(24)
            .frame(maxWidth: 860, alignment: .leading)
        }
        .fileImporter(
            isPresented: $isImportingFiles,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                model.addDraftFiles(urls)
            case .failure(let error):
                model.presentedError = error.localizedDescription
            }
        }
        .task {
            await model.load()
        }
    }

    private var header: some View {
        PageHeader(
            title: "Neues Secret erstellen",
            subtitle: "Text, Dateien oder beides in einem Schritt hochladen. Der Upload nutzt die konfigurierte API und zeigt danach direkt den erzeugten Share-Link."
        )
    }

    private var overviewStrip: some View {
        MetricStrip {
            overviewMetric("TTL", value: model.draft.ttlPreset.label)
            overviewMetric("Dateien", value: "\(model.draft.selectedFiles.count)")
            overviewMetric("Passwort", value: model.draft.password.isEmpty ? "Nein" : "Ja")
            overviewMetric("One-Time", value: model.draft.oneTime ? "Ja" : "Nein")
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Nachricht")
                .font(.headline)

            TextEditor(text: contentBinding)
                .font(.body)
                .frame(minHeight: 180)
                .padding(8)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color(nsColor: .separatorColor).opacity(0.4), lineWidth: 1)
                )
                .accessibilityLabel("Nachricht")

            Text(model.draft.trimmedContent.isEmpty ? "Optional. Du kannst auch nur Dateien teilen." : "\(model.draft.trimmedContent.count) Zeichen")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()

            HStack {
                if model.isUploading {
                    ProgressView("Secret wird erstellt …")
                        .controlSize(.small)
                } else {
                    SubtleNote(text: uploadHint)
                }

                Spacer()

                Button("Zurücksetzen") {
                    model.clearDraft()
                }
                .buttonStyle(.bordered)
                .disabled(model.isUploading || !model.draft.hasPayload)
                .help(resetButtonHelpText)

                Button("Secret erstellen") {
                    Task { @MainActor in
                        if await model.uploadDraft() {
                            dismiss()
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canUploadDraft)
                .help(createSecretButtonHelpText)
            }

            if !model.lastUploadSummary.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Erstellt")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        Text(model.lastUploadSummary)
                            .font(.footnote)
                            .textSelection(.enabled)
                            .lineLimit(2)

                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(model.lastUploadSummary, forType: .string)
                        } label: {
                            Image(systemName: "doc.on.doc")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Share-Link kopieren")
                    }
                }
            }
        }
    }

    private var uploadHint: String {
        if model.apiKey.isEmpty {
            return "API-Key fehlt. Bitte in den Einstellungen hinterlegen."
        }
        if !model.draft.hasPayload {
            return "Füge Text oder mindestens eine Datei hinzu."
        }
        return "Nach dem Upload erscheint der Share-Link hier."
    }

    private var oneTimeStateHint: String {
        if model.draft.oneTime {
            return "Aktiv: Secret wird nach dem ersten erfolgreichen Abruf gelöscht."
        }
        return "Inaktiv: Secret bleibt bis zum Ablaufzeitpunkt abrufbar."
    }

    private var resetButtonHelpText: String {
        if model.isUploading {
            return "Während eines laufenden Uploads nicht möglich."
        }
        if !model.draft.hasPayload {
            return "Es gibt aktuell nichts zum Zurücksetzen."
        }
        return "Entwurf zurücksetzen"
    }

    private var createSecretButtonHelpText: String {
        if model.isUploading {
            return "Upload läuft bereits."
        }
        if model.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "API-Key fehlt. Bitte in den Einstellungen hinterlegen."
        }
        if !model.draft.hasPayload {
            return "Füge Text oder mindestens eine Datei hinzu."
        }
        return "Secret erstellen"
    }

    private var fileSummary: String {
        switch model.draft.selectedFiles.count {
        case 0: return "Keine Dateien ausgewählt"
        case 1: return "1 Datei ausgewählt"
        default: return "\(model.draft.selectedFiles.count) Dateien ausgewählt"
        }
    }

    private func summaryRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .lineLimit(1)
        }
    }

    private func overviewMetric(_ title: String, value: String) -> some View {
        MetricItem(title: title, value: value)
    }

    private var titleBinding: Binding<String> {
        Binding(
            get: { model.draft.title },
            set: { model.draft.title = $0 }
        )
    }

    private var passwordBinding: Binding<String> {
        Binding(
            get: { model.draft.password },
            set: { model.draft.password = $0 }
        )
    }

    private var ttlBinding: Binding<TTLPreset> {
        Binding(
            get: { model.draft.ttlPreset },
            set: { model.draft.ttlPreset = $0 }
        )
    }

    private var oneTimeBinding: Binding<Bool> {
        Binding(
            get: { model.draft.oneTime },
            set: { model.draft.oneTime = $0 }
        )
    }

    private var contentBinding: Binding<String> {
        Binding(
            get: { model.draft.content },
            set: { model.draft.content = $0 }
        )
    }

    private func fileSizeLabel(for url: URL) -> String {
        let resourceValues = try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
        if resourceValues?.isDirectory == true {
            return "Ordner"
        }

        guard let fileSize = resourceValues?.fileSize else {
            return "Größe unbekannt"
        }

        return ByteCountFormatter.string(fromByteCount: Int64(fileSize), countStyle: .file)
    }
}

#Preview {
    ComposeShareView()
        .environment(ShareAppModel())
}
