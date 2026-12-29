import XCTest
@testable import ShiftoverProtocol

final class ConversationImageTests: XCTestCase {

    private func message(images: [MessageImageDTO]?) -> AgentMessageDTO {
        AgentMessageDTO(id: "u1", timestamp: Date(timeIntervalSince1970: 1_798_000_000), role: .tool, title: "Read",
                        text: "shot.png", expanded: nil, tokens: nil, images: images)
    }

    func testAMessageFromAnOlderMacDecodesWithoutImages() throws {
        let old = Data(#"{"id":"u1","timestamp":0,"role":"user","title":"Prompt","text":"hi"}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(AgentMessageDTO.self, from: old).images)
    }

    func testAnOlderPhoneStillReadsAMessageWithImages() throws {
        struct Legacy: Decodable { let id: String; let title: String; let text: String? }
        let sent = try JSONEncoder().encode(message(images: [MessageImageDTO(id: "a", width: 10, height: 20)]))
        XCTAssertEqual(try JSONDecoder().decode(Legacy.self, from: sent).text, "shot.png")
    }

    func testMessagesWithoutImagesSayNothingAboutThem() throws {
        let sent = String(decoding: try JSONEncoder().encode(message(images: nil)), as: UTF8.self)
        XCTAssertFalse(sent.contains("images"))
    }

    /// The desktop sends a message again when its hash changes, which is how a
    /// tool's picture reaches a thread that already shows the call.
    func testAnImageArrivingChangesTheMessage() {
        let image = MessageImageDTO(id: "a", width: 10, height: 20)
        XCTAssertNotEqual(message(images: nil), message(images: [image]))
        XCTAssertNotEqual(message(images: nil).hashValue, message(images: [image]).hashValue)
    }

    func testAskingForAnImageIsAReadGuestsMayNotMake() throws {
        let method = RPCMethod.conversationImage(conversationID: UUID(), imageID: "a", maxPixelSize: 720)
        XCTAssertFalse(method.isWrite)
        XCTAssertEqual(method.guestScope, .denied)
        XCTAssertEqual(try JSONDecoder().decode(RPCMethod.self, from: JSONEncoder().encode(method)), method)
    }
}
