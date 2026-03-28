//
//  sgshare_desktopTests.swift
//  sgshare_desktopTests
//
//  Created by Julius Hunold on 2026-03-28.
//

import Foundation
import Testing
@testable import sgshare_desktop

@MainActor
struct sgshare_desktopTests {
    @Test func shareDraftTitleFallsBackToFileName() async throws {
        var draft = ShareDraft()
        draft.selectedFiles = [URL(filePath: "/tmp/example.pdf")]

        #expect(draft.normalizedTitle == "example.pdf")
    }

    @Test func secretResponseDecodesAPIKeys() async throws {
        let payload = """
        {
          "id": "RaG4YhZrn6FF8Vnp3SPAbm",
          "shareToken": "abc123token1",
          "deleteToken": "xyz789dele2",
          "shareUrl": "https://share.sgalinski.de/s/RaG4YhZrn6FF8Vnp3SPAbm.abc123token1",
          "deleteUrl": "https://share.sgalinski.de/d/RaG4YhZrn6FF8Vnp3SPAbm.xyz789dele2",
          "expiresAt": "2024-03-20T14:30:00+00:00",
          "contentSha512": null,
          "combinedSha512": null,
          "attachmentCount": 0,
          "attachments": []
        }
        """

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let response = try decoder.decode(SecretResponse.self, from: Data(payload.utf8))

        #expect(response.shareURL.absoluteString.contains("/s/"))
        #expect(response.deleteURL?.absoluteString.contains("/d/") == true)
    }

    @Test func ttlPresetMapsToExpectedSeconds() async throws {
        #expect(TTLPreset.minutes15.seconds == 900)
        #expect(TTLPreset.days7.seconds == 604_800)
    }

    @Test func shareRecordStatusUsesLatestDeleteReason() async throws {
        let createEntry = AuditLogEntry(
            type: .create,
            secretId: "RaG4YhZrn6FF8Vnp3SPAbm",
            createdAt: Date(timeIntervalSince1970: 100),
            reason: nil
        )
        let deleteEntry = AuditLogEntry(
            type: .delete,
            secretId: "RaG4YhZrn6FF8Vnp3SPAbm",
            createdAt: Date(timeIntervalSince1970: 200),
            reason: "one-time"
        )

        let record = ShareRecord(
            id: UUID(),
            title: "Demo",
            content: "abc",
            ttl: 3600,
            oneTime: true,
            passwordProtected: false,
            password: nil,
            fileNames: [],
            createdAt: Date(timeIntervalSince1970: 50),
            response: sampleResponse(secretId: "RaG4YhZrn6FF8Vnp3SPAbm"),
            auditHistory: [createEntry, deleteEntry]
        )

        #expect(record.status == .deletedOneTime)
        #expect(record.status.isDeleted)
    }

    @Test func shareRecordStatusDefaultsToCreatedWithoutHistory() async throws {
        let record = ShareRecord(
            id: UUID(),
            title: "Demo",
            content: "",
            ttl: 3600,
            oneTime: false,
            passwordProtected: false,
            password: nil,
            fileNames: [],
            createdAt: Date(timeIntervalSince1970: 50),
            response: sampleResponse(secretId: "RaG4YhZrn6FF8Vnp3SPAbm"),
            auditHistory: []
        )

        #expect(record.status == .created)
        #expect(!record.status.isDeleted)
    }

    @Test func shareRecordNormalizesFolderAndTags() async throws {
        let record = ShareRecord(
            id: UUID(),
            title: "Demo",
            folder: "  Team A  ",
            tags: [" vertraulich ", "VERTRAULICH", "", "kunde"],
            content: "",
            ttl: 3600,
            oneTime: false,
            passwordProtected: false,
            password: nil,
            fileNames: [],
            createdAt: Date(timeIntervalSince1970: 50),
            response: sampleResponse(secretId: "RaG4YhZrn6FF8Vnp3SPAbm"),
            auditHistory: []
        )

        #expect(record.folder == "Team A")
        #expect(record.tags == ["vertraulich", "kunde"])
    }

    @Test func auditLogEntryDecodesServerDatePayload() async throws {
        let payload = """
        {
          "type": "reveal",
          "secretId": "secret-1",
          "createdAt": {
            "date": "2026-03-28 10:15:30.000000",
            "timezone_type": 3,
            "timezone": "UTC"
          },
          "reason": null
        }
        """

        let entry = try JSONDecoder().decode(AuditLogEntry.self, from: Data(payload.utf8))

        #expect(entry.type == .reveal)
        #expect(entry.secretId == "secret-1")
        #expect(entry.createdAt == Date(timeIntervalSince1970: 1_774_692_930))
    }

    @Test func workflowServiceExtractsSecretIdAndTokenFromShareLink() async throws {
        let service = ShareWorkflowService()
        let draft = SecretDownloadDraft(
            shareLink: "https://share.sgalinski.de/s/SecretABC.TokenXYZ",
            secretId: "",
            token: "",
            password: ""
        )

        let updatedDraft = try service.applyShareLink(to: draft)

        #expect(updatedDraft.secretId == "SecretABC")
        #expect(updatedDraft.token == "TokenXYZ")
    }

    @Test func workflowServiceRejectsInvalidShareLink() async throws {
        let service = ShareWorkflowService()
        let draft = SecretDownloadDraft(
            shareLink: "https://share.sgalinski.de/not-a-secret",
            secretId: "",
            token: "",
            password: ""
        )

        #expect(throws: ShareClientError.self) {
            _ = try service.applyShareLink(to: draft)
        }
    }

    @Test func workflowServiceQuickShareUsesOnlyFileURLs() async throws {
        let service = ShareWorkflowService()
        let fileURL = URL(filePath: "/tmp/report.pdf")
        let webURL = URL(string: "https://example.com/report.pdf")!

        let quickDraft = service.quickShareDraft(from: [fileURL, webURL], ttlPreset: .hours12)

        #expect(quickDraft?.ttlPreset == .hours12)
        #expect(quickDraft?.selectedFiles == [fileURL])
    }

    @Test func recordServiceCountsStatusesAcrossRecords() async throws {
        let service = ShareRecordService()
        let createdRecord = ShareRecord(
            id: UUID(),
            title: "Created",
            content: "",
            ttl: 3600,
            oneTime: false,
            passwordProtected: false,
            password: nil,
            fileNames: [],
            createdAt: Date(timeIntervalSince1970: 50),
            response: sampleResponse(secretId: "created"),
            auditHistory: []
        )
        let revealedRecord = ShareRecord(
            id: UUID(),
            title: "Revealed",
            content: "",
            ttl: 3600,
            oneTime: false,
            passwordProtected: false,
            password: nil,
            fileNames: [],
            createdAt: Date(timeIntervalSince1970: 60),
            response: sampleResponse(secretId: "revealed"),
            auditHistory: [AuditLogEntry(type: .reveal, secretId: "revealed", createdAt: Date(timeIntervalSince1970: 100), reason: nil)]
        )
        let deletedRecord = ShareRecord(
            id: UUID(),
            title: "Deleted",
            content: "",
            ttl: 3600,
            oneTime: true,
            passwordProtected: false,
            password: nil,
            fileNames: [],
            createdAt: Date(timeIntervalSince1970: 70),
            response: sampleResponse(secretId: "deleted"),
            auditHistory: [AuditLogEntry(type: .delete, secretId: "deleted", createdAt: Date(timeIntervalSince1970: 120), reason: "one-time")]
        )

        let records = [createdRecord, revealedRecord, deletedRecord]
        let counts = service.statusCounts(for: records)

        #expect(counts[.created] == 1)
        #expect(counts[.revealed] == 1)
        #expect(counts[.deletedOneTime] == 1)
        #expect(service.activeRecordCount(for: records) == 2)
        #expect(service.deletedRecordCount(for: records) == 1)
        #expect(service.openedRecordCount(for: records) == 2)
    }

    @Test func recordServiceDeleteKeepsExistingSelectionWhenAnotherRecordIsRemoved() async throws {
        let service = ShareRecordService()
        let firstRecord = sampleRecord(secretId: "first")
        let secondRecord = sampleRecord(secretId: "second")

        let result = service.deleteRecord(firstRecord.id, from: [firstRecord, secondRecord], selectedRecordID: secondRecord.id)

        #expect(result.records == [secondRecord])
        #expect(result.selectedRecordID == secondRecord.id)
    }

    @Test func recordServiceUpdateTitleRejectsBlankValue() async throws {
        let service = ShareRecordService()
        let record = sampleRecord(secretId: "title-test")

        #expect(throws: ShareClientError.self) {
            _ = try service.updateTitle(in: [record], recordID: record.id, to: "   ")
        }
    }

    private func sampleResponse(secretId: String) -> SecretResponse {
        SecretResponse(
            id: secretId,
            shareToken: "shareToken",
            deleteToken: "deleteToken",
            shareURL: URL(string: "https://share.sgalinski.de/s/\(secretId).shareToken")!,
            deleteURL: URL(string: "https://share.sgalinski.de/d/\(secretId).deleteToken"),
            expiresAt: Date().addingTimeInterval(3_600),
            contentSHA512: nil,
            combinedSHA512: nil,
            attachmentCount: 0,
            attachments: []
        )
    }

    private func sampleRecord(secretId: String) -> ShareRecord {
        ShareRecord(
            id: UUID(),
            title: "Demo \(secretId)",
            content: "",
            ttl: 3600,
            oneTime: false,
            passwordProtected: false,
            password: nil,
            fileNames: [],
            createdAt: Date(timeIntervalSince1970: 50),
            response: sampleResponse(secretId: secretId),
            auditHistory: []
        )
    }
}
