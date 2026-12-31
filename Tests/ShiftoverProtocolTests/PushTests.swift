import XCTest
@testable import ShiftoverProtocol

/// The lock-screen push is workspace content crossing two parties that must not
/// read it. These pin that only the paired phone can open it, only the paired
/// Mac can have sealed it, and a stale or edited one is refused.
final class PushSealingTests: XCTestCase {

    private let mac = RemoteIdentityKey()
    private let phone = RemoteIdentityKey()

    private func content(sentAt: Date = Date(), body: String = "Allow Bash: rm -rf build?")
    -> PushContent {
        // With a pane, so the APNs size check below covers the largest envelope.
        PushContent(kind: .permission, worktreeID: UUID(), paneID: UUID(), title: "shiftover · feat/relay",
                    subtitle: "Needs your permission", body: body, sentAt: sentAt)
    }

    func testPairedPhoneOpensWhatThePairedMacSealed() throws {
        let original = content()
        let sealed = try PushSealing.seal(original, toPhoneKey: phone.publicKeyData, from: mac)
        let opened = try XCTUnwrap(PushSealing.open(sealed, with: phone,
                                                    fromAnyOf: [mac.publicKeyData]))
        XCTAssertEqual(opened.content, original)
        XCTAssertEqual(opened.macKey, mac.publicKeyData)
    }

    func testNumberedOptionsReachThePhoneAndPickItsButtons() throws {
        let question = PushContent(kind: .input, worktreeID: UUID(), paneID: UUID(), title: "app · main", subtitle: nil,
                                   body: "Which platform?\n1. iOS\n2. macOS", choiceCount: 2)
        let sealed = try PushSealing.seal(question, toPhoneKey: phone.publicKeyData, from: mac)
        let opened = try XCTUnwrap(PushSealing.open(sealed, with: phone, fromAnyOf: [mac.publicKeyData]))
        XCTAssertEqual(opened.content.choiceCount, 2)
        XCTAssertEqual(opened.content.categoryIdentifier, "shiftover.choices.2")
        // More options than iOS has room for: answered in the app.
        for count in [nil, 0, 1, 5] {
            let other = PushContent(kind: .input, worktreeID: UUID(), title: "", subtitle: nil, body: "", choiceCount: count)
            XCTAssertEqual(other.categoryIdentifier, "shiftover.input")
        }
    }

    func testCiphertextShowsNothingOfTheQuestion() throws {
        let sealed = try PushSealing.seal(content(), toPhoneKey: phone.publicKeyData, from: mac)
        let wire = try JSONEncoder().encode(sealed)
        for secret in ["rm -rf", "shiftover", "feat/relay", "permission"] {
            XCTAssertNil(wire.range(of: Data(secret.utf8)), secret)
        }
    }

    func testAnotherPhoneCannotOpenIt() throws {
        let sealed = try PushSealing.seal(content(), toPhoneKey: phone.publicKeyData, from: mac)
        XCTAssertNil(PushSealing.open(sealed, with: RemoteIdentityKey(),
                                      fromAnyOf: [mac.publicKeyData]))
    }

    func testPushFromAnUnpairedSenderIsRefused() throws {
        // Anyone can encrypt to the phone's public key. Auth mode is what makes
        // "sealed by someone else" fail rather than show a forged question.
        let forger = RemoteIdentityKey()
        let sealed = try PushSealing.seal(content(), toPhoneKey: phone.publicKeyData, from: forger)
        XCTAssertNil(PushSealing.open(sealed, with: phone, fromAnyOf: [mac.publicKeyData]))
    }

    func testFindsWhichOfSeveralMacsSentIt() throws {
        let other = RemoteIdentityKey()
        let sealed = try PushSealing.seal(content(), toPhoneKey: phone.publicKeyData, from: mac)
        let opened = PushSealing.open(sealed, with: phone,
                                      fromAnyOf: [other.publicKeyData, mac.publicKeyData])
        XCTAssertEqual(opened?.macKey, mac.publicKeyData)
    }

    func testTamperedPushIsRefused() throws {
        let sealed = try PushSealing.seal(content(), toPhoneKey: phone.publicKeyData, from: mac)
        var ciphertext = sealed.ciphertext
        ciphertext[ciphertext.startIndex] ^= 0x01
        let edited = SealedPush(encapsulatedKey: sealed.encapsulatedKey, ciphertext: ciphertext)
        XCTAssertNil(PushSealing.open(edited, with: phone, fromAnyOf: [mac.publicKeyData]))
    }

    func testStalePushIsDropped() throws {
        // A relay that held a push back, or replays one, must not surface a
        // question that was answered long ago.
        let old = content(sentAt: Date().addingTimeInterval(-PushSealing.maxAge - 1))
        let sealed = try PushSealing.seal(old, toPhoneKey: phone.publicKeyData, from: mac)
        XCTAssertNil(PushSealing.open(sealed, with: phone, fromAnyOf: [mac.publicKeyData]))
    }

    func testLongBodiesAreCutToFitAPNs() throws {
        let long = String(repeating: "é", count: 5_000)   // 2 bytes each
        let sealed = try PushSealing.seal(content(body: long), toPhoneKey: phone.publicKeyData, from: mac)
        let body = try XCTUnwrap(PushSealing.open(sealed, with: phone,
                                                  fromAnyOf: [mac.publicKeyData])).content.body
        XCTAssertLessThanOrEqual(body.utf8.count, PushSealing.maxBodyBytes)
        XCTAssertTrue(body.hasSuffix("…"))
        // Envelope stays well inside APNs' 4 KB once base64'd.
        XCTAssertLessThan(try JSONEncoder().encode(sealed).count, 3_400)
    }

    func testTruncationNeverSplitsACharacter() {
        let cut = PushSealing.truncated("👍👍👍👍", maxBytes: 11)
        XCTAssertEqual(cut, "👍👍…")
        XCTAssertEqual(PushSealing.truncated("short", maxBytes: 100), "short")
    }

    func testThePaneSurvivesSealing() throws {
        let original = PushContent(kind: .input, worktreeID: UUID(), paneID: UUID(), title: "t",
                                   subtitle: nil, body: String(repeating: "x", count: 5_000))
        let sealed = try PushSealing.seal(original, toPhoneKey: phone.publicKeyData, from: mac)
        let opened = try XCTUnwrap(PushSealing.open(sealed, with: phone, fromAnyOf: [mac.publicKeyData]))
        XCTAssertEqual(opened.content.paneID, original.paneID)
    }

    func testAPushFromAnOlderMacHasNoPane() throws {
        // What a Mac built before `paneID` existed encodes.
        let old = #"{"kind":"done","worktreeID":"\#(UUID().uuidString)","title":"t","body":"b","sentAt":0}"#
        let content = try JSONDecoder().decode(PushContent.self, from: Data(old.utf8))
        XCTAssertNil(content.paneID)
    }

    func testCategoryIdentifiersAreStable() {
        XCTAssertEqual(content().categoryIdentifier, "shiftover.permission")
    }
}

/// The usage box keeps the phone's lock-screen widget current while the app
/// is closed. These pin that it opens only as a usage box, from the paired
/// Mac, fits an APNs payload, and is refused once stale.
final class UsagePushSealingTests: XCTestCase {

    private let mac = RemoteIdentityKey()
    private let phone = RemoteIdentityKey()

    private func providers(detail: String? = nil) -> [ProviderUsageDTO] {
        ["claude", "codex", "antigravity", "opencode", "copilot", "cursor"].map { id in
            ProviderUsageDTO(id: id, name: id.capitalized, plan: "pro", state: "ready", updatedAt: Date(), windows: [
                ProviderUsageWindowDTO(label: "5-hour window", percentUsed: 38.4, resetsAt: Date(timeIntervalSinceNow: 4000),
                                       detail: detail, kind: ProviderUsageWindowDTO.sessionKind),
                ProviderUsageWindowDTO(label: "Weekly", percentUsed: 61, resetsAt: Date(timeIntervalSinceNow: 90000),
                                       detail: detail, kind: ProviderUsageWindowDTO.weeklyKind),
                ProviderUsageWindowDTO(label: "Weekly (Sonnet)", percentUsed: 12, resetsAt: Date(timeIntervalSinceNow: 90000),
                                       detail: detail, kind: ProviderUsageWindowDTO.otherKind)])
        }
    }

    func testPairedPhoneOpensWhatThePairedMacSealed() throws {
        let original = UsagePushContent(providers: providers())
        let sealed = try UsagePushSealing.seal(original, toPhoneKey: phone.publicKeyData, from: mac)
        let opened = try XCTUnwrap(UsagePushSealing.open(sealed, with: phone, fromAnyOf: [mac.publicKeyData]))
        XCTAssertEqual(opened.content.providers.map(\.id), original.providers.map(\.id))
        XCTAssertEqual(opened.content.providers.first?.windows.first?.percentUsed, 38.4)
        XCTAssertEqual(opened.macKey, mac.publicKeyData)
        XCTAssertNil(UsagePushSealing.open(sealed, with: phone, fromAnyOf: [RemoteIdentityKey().publicKeyData]))
    }

    func testUsageBoxesAndAgentPushesCannotBeOpenedAsEachOther() throws {
        let usage = try UsagePushSealing.seal(UsagePushContent(providers: providers()),
                                              toPhoneKey: phone.publicKeyData, from: mac)
        XCTAssertNil(PushSealing.open(usage, with: phone, fromAnyOf: [mac.publicKeyData]))
        let push = try PushSealing.seal(PushContent(kind: .done, worktreeID: UUID(), title: "t", subtitle: nil, body: "b"),
                                        toPhoneKey: phone.publicKeyData, from: mac)
        XCTAssertNil(UsagePushSealing.open(push, with: phone, fromAnyOf: [mac.publicKeyData]))
    }

    func testStaleOrFutureBoxesAreRefused() throws {
        for sentAt in [Date(timeIntervalSinceNow: -UsagePushSealing.maxAge - 5), Date(timeIntervalSinceNow: 600)] {
            let sealed = try UsagePushSealing.seal(UsagePushContent(providers: providers(), sentAt: sentAt),
                                                   toPhoneKey: phone.publicKeyData, from: mac)
            XCTAssertNil(UsagePushSealing.open(sealed, with: phone, fromAnyOf: [mac.publicKeyData]))
        }
    }

    /// Every provider with three windows fits an APNs payload; long details are
    /// dropped to make room rather than any provider.
    func testAFullReportFitsAnAPNsPayload() throws {
        let sealed = try UsagePushSealing.seal(UsagePushContent(providers: providers(detail: String(repeating: "$", count: 400))),
                                               toPhoneKey: phone.publicKeyData, from: mac)
        let payload = try JSONSerialization.data(withJSONObject: [
            "aps": ["content-available": 1],
            "s": ["k": sealed.encapsulatedKey.base64EncodedString(), "c": sealed.ciphertext.base64EncodedString()]])
        XCTAssertLessThanOrEqual(payload.count, 4096)
        let opened = try XCTUnwrap(UsagePushSealing.open(sealed, with: phone, fromAnyOf: [mac.publicKeyData]))
        XCTAssertEqual(opened.content.providers.count, 6)
        XCTAssertNil(opened.content.providers.first?.windows.first?.detail)
    }

    func testAReportTooLargeEvenWithoutDetailsIsRefused() {
        let many = (0..<80).flatMap { _ in providers() }
        XCTAssertThrowsError(try UsagePushSealing.seal(UsagePushContent(providers: many),
                                                       toPhoneKey: phone.publicKeyData, from: mac))
    }
}
