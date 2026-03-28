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
        #expect(response.deleteURL.absoluteString.contains("/d/"))
    }

    @Test func ttlPresetMapsToExpectedSeconds() async throws {
        #expect(TTLPreset.minutes15.seconds == 900)
        #expect(TTLPreset.days7.seconds == 604_800)
    }
}
