import XCTest
@testable import ShiftoverProtocol

final class WalkthroughTests: XCTestCase {

    /// Making one runs an agent on the Mac and sends it the code.
    func testReadingOneIsAReadAndMakingOneIsAWrite() throws {
        let id = UUID()
        XCTAssertFalse(RPCMethod.diffWalkthrough(worktreeID: id).isWrite)
        XCTAssertTrue(RPCMethod.startDiffWalkthrough(worktreeID: id).isWrite)
        XCTAssertTrue(RPCMethod.cancelDiffWalkthrough(worktreeID: id).isWrite)
        for method in [RPCMethod.diffWalkthrough(worktreeID: id), .startDiffWalkthrough(worktreeID: id),
                       .cancelDiffWalkthrough(worktreeID: id)] {
            XCTAssertEqual(method.guestScope, .denied)
            XCTAssertEqual(try JSONDecoder().decode(RPCMethod.self, from: JSONEncoder().encode(method)), method)
        }
    }

    func testItSurvivesTheWire() throws {
        let walkthrough = DiffWalkthroughDTO(
            state: .ready, provider: "Claude", subject: "feat/x against main", isOutdated: true, overview: "Two ideas.",
            steps: [.init(title: "The fix", body: "**Why**", hunkIDs: ["H1"])],
            hunks: [.init(id: "H1", path: "a.swift", header: "@@ -1 +1 @@", text: "-old\n+new")])
        let result = RPCResult.diffWalkthrough(walkthrough)
        XCTAssertEqual(try JSONDecoder().decode(RPCResult.self, from: JSONEncoder().encode(result)), result)
    }

    func testAStateFromANewerMacIsNotAnError() throws {
        let sent = Data(#"{"state":"queued","isOutdated":false,"steps":[],"hunks":[]}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(DiffWalkthroughDTO.self, from: sent).state, .unknown)
    }
}
