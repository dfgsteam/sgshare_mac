//
//  sgshare_desktopTests.swift
//  sgshare_desktopTests
//
//  Created by Julius Hunold on 2026-03-28.
//

import Testing
@testable import sgshare_desktop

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
}
