import Foundation
import XCTest
@testable import NarrasonTerminalCore

final class TerminalPlayerTests: XCTestCase {
    private func configuration(avatar: String = "data:image/png;base64,YQ==") throws -> TerminalConfiguration {
        let json = """
        {"activePersonaId":"default","personas":[
          {"id":"default","name":"默认人物","avatar":"data:image/png;base64,Yg==","language":{"targetRatio":0.6}},
          {"id":"speaker","name":"讲述人","avatar":"\(avatar)","language":{"targetRatio":0.8}}
        ]}
        """
        return try JSONDecoder().decode(TerminalConfiguration.self, from: Data(json.utf8))
    }

    func testPendingAutomaticSelectionUsesAppIconWithoutBorrowingDefaultPersona() throws {
        let config = try configuration()
        for identity in [TerminalPlayerIdentity(), TerminalPlayerIdentity(personaID: "auto")] {
            XCTAssertNil(identity.persona(in: config))
            XCTAssertEqual(identity.avatar(in: config), .appIcon)
            XCTAssertEqual(identity.avatar(in: nil), .appIcon)
            XCTAssertEqual(identity.displayLine(in: config), "正在选择讲述人 · — · —")
        }
    }

    func testIdentityMetadataResolvesAvatarBeforeCompletionWithoutTitle() throws {
        let data = Data(#"{"type":"metadata","persona":"speaker","effective_compression":0.8,"effective_speed":1.3}"#.utf8)
        let envelope = try JSONDecoder().decode(TerminalStreamEnvelope.self, from: data)
        XCTAssertNil(envelope.displayTitle)
        let identity = try XCTUnwrap(envelope.playerIdentity)
        XCTAssertEqual(identity.personaID, "speaker")
        XCTAssertEqual(identity.avatar(in: try configuration()).imageData, Data([97]))
        XCTAssertFalse(identity.avatar(in: try configuration()).usesAppIcon)
        XCTAssertEqual(identity.displayLine(in: try configuration()), "讲述人 · 0.8c · 1.3x")
    }

    func testTitleOnlyMetadataDoesNotResetResolvedIdentity() throws {
        let data = Data(#"{"type":"metadata","display_title":"文章标题"}"#.utf8)
        let envelope = try JSONDecoder().decode(TerminalStreamEnvelope.self, from: data)
        XCTAssertNil(envelope.playerIdentity)
        XCTAssertEqual(envelope.displayTitle, "文章标题")
    }

    func testResolvedPlaybackUsesSameAvatarWithoutNeedingHistoryEntry() throws {
        let identity = TerminalPlayerIdentity(personaID: "speaker", compression: 0.8, speed: 1.3)
        let config = try configuration()
        XCTAssertEqual(identity.persona(in: config)?.id, "speaker")
        XCTAssertEqual(identity.avatar(in: config).name, "讲述人")
        XCTAssertEqual(identity.avatar(in: config).imageData, Data([97]))
        XCTAssertEqual(identity.displayLine(in: config), "讲述人 · 0.8c · 1.3x")
    }

    func testArtworkReturnsToAppMarkAfterNarrationEvenWithRetainedIdentity() throws {
        let config = try configuration()
        let identity = TerminalPlayerIdentity(personaID: "speaker", compression: 0.8, speed: 1.3)
        XCTAssertEqual(TerminalPlayerIdentity().avatar(in: config, isNarrating: true), .appIcon)
        XCTAssertEqual(identity.avatar(in: config, isNarrating: true).imageData, Data([97]))
        // A finished recording may remain loaded with its resolved identity.
        XCTAssertEqual(identity.avatar(in: config, isNarrating: false), .appIcon)
        // Replaying the same retained recording restores its reader artwork.
        XCTAssertEqual(identity.avatar(in: config, isNarrating: true).imageData, Data([97]))
    }

    func testDeletedPersonaDoesNotBorrowDefaultAvatar() throws {
        let identity = TerminalPlayerIdentity(personaID: "deleted", compression: 0.6, speed: 1)
        let config = try configuration()
        XCTAssertNil(identity.persona(in: config))
        XCTAssertEqual(identity.avatar(in: config).name, "deleted")
        XCTAssertNil(identity.avatar(in: config).imageData)
        XCTAssertEqual(identity.displayLine(in: config), "deleted · 0.6c · 1x")
    }

    func testConfigurationRefreshResolvesAvatarFromStableID() throws {
        let identity = TerminalPlayerIdentity(personaID: "speaker")
        XCTAssertEqual(identity.avatar(in: nil).name, "speaker")
        XCTAssertNil(identity.avatar(in: nil).imageData)
        XCTAssertEqual(identity.avatar(in: try configuration()).imageData, Data([97]))
        XCTAssertEqual(identity.avatar(in: try configuration(avatar: "data:image/jpeg;base64,Yw==")).imageData, Data([99]))
    }

    func testHighResolutionAvatarDecodesBeyondLegacyLimit() throws {
        let bytes = Data(repeating: 97, count: 240000)
        let value = "data:image/jpeg;base64," + bytes.base64EncodedString()
        let avatar = TerminalPlayerIdentity(personaID: "speaker").avatar(in: try configuration(avatar: value))
        XCTAssertEqual(avatar.imageData, bytes)
        XCTAssertFalse(avatar.usesAppIcon)
    }

    func testUnsupportedAndMalformedAvatarsUseInitialFallback() throws {
        for value in ["https://example.com/avatar.png", "data:image/png;base64,not-base64!"] {
            let avatar = TerminalPlayerIdentity(personaID: "speaker").avatar(in: try configuration(avatar: value))
            XCTAssertEqual(avatar.name, "讲述人")
            XCTAssertNil(avatar.imageData)
        }
    }
}
