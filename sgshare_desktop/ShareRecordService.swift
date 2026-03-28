import Foundation

struct ShareRecordService {
    func selectedRecord(from records: [ShareRecord], selectedRecordID: UUID?) -> ShareRecord? {
        guard let selectedRecordID else { return records.first }
        return records.first(where: { $0.id == selectedRecordID })
    }

    func historySummary(for records: [ShareRecord]) -> String {
        "\(records.count) Einträge im Verlauf"
    }

    func statusCounts(for records: [ShareRecord]) -> [ShareRecordStatus: Int] {
        var counts = Dictionary(uniqueKeysWithValues: ShareRecordStatus.allCases.map { ($0, 0) })

        for record in records {
            counts[record.status, default: 0] += 1
        }

        return counts
    }

    func activeRecordCount(for records: [ShareRecord]) -> Int {
        records.filter { !$0.status.isDeleted }.count
    }

    func deletedRecordCount(for records: [ShareRecord]) -> Int {
        records.filter { $0.status.isDeleted }.count
    }

    func openedRecordCount(for records: [ShareRecord]) -> Int {
        records.filter { record in
            if record.status == .revealed || record.status == .downloaded || record.status == .deletedOneTime {
                return true
            }
            return record.auditHistory.contains(where: { $0.type == .reveal })
        }.count
    }

    func expiredRecordCount(for records: [ShareRecord]) -> Int {
        records.filter { $0.status == .deletedExpired }.count
    }

    func updateTitle(in records: [ShareRecord], recordID: UUID, to value: String) throws -> [ShareRecord] {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ShareClientError.validation("Der Titel darf nicht leer sein.")
        }

        guard let index = records.firstIndex(where: { $0.id == recordID }) else { return records }
        guard records[index].title != trimmed else { return records }

        var updatedRecords = records
        updatedRecords[index].title = trimmed
        return updatedRecords
    }

    func updateFolder(in records: [ShareRecord], recordID: UUID, to value: String) -> [ShareRecord] {
        let normalizedFolder = normalizedFolderName(from: value)
        guard let index = records.firstIndex(where: { $0.id == recordID }) else { return records }
        guard records[index].folder != normalizedFolder else { return records }

        var updatedRecords = records
        updatedRecords[index].folder = normalizedFolder
        return updatedRecords
    }

    func addTag(_ rawTag: String, to recordID: UUID, in records: [ShareRecord]) -> [ShareRecord] {
        let trimmed = rawTag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return records }
        guard let index = records.firstIndex(where: { $0.id == recordID }) else { return records }

        let alreadyExists = records[index].tags.contains { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
        guard !alreadyExists else { return records }

        var updatedRecords = records
        updatedRecords[index].tags.append(trimmed)
        return updatedRecords
    }

    func removeTag(_ tag: String, from recordID: UUID, in records: [ShareRecord]) -> [ShareRecord] {
        guard let index = records.firstIndex(where: { $0.id == recordID }) else { return records }

        var updatedRecords = records
        let previousCount = updatedRecords[index].tags.count
        updatedRecords[index].tags.removeAll { $0.caseInsensitiveCompare(tag) == .orderedSame }
        guard updatedRecords[index].tags.count != previousCount else { return records }
        return updatedRecords
    }

    func deleteRecord(_ recordID: UUID, from records: [ShareRecord], selectedRecordID: UUID?) -> (records: [ShareRecord], selectedRecordID: UUID?) {
        guard let index = records.firstIndex(where: { $0.id == recordID }) else {
            return (records, selectedRecordID)
        }

        var updatedRecords = records
        updatedRecords.remove(at: index)

        let updatedSelection: UUID?
        if selectedRecordID == recordID {
            updatedSelection = updatedRecords.first?.id
        } else {
            updatedSelection = selectedRecordID
        }

        return (updatedRecords, updatedSelection)
    }

    private func normalizedFolderName(from value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
