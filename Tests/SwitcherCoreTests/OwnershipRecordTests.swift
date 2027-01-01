import XCTest
@testable import SwitcherCore

final class OwnershipRecordTests: XCTestCase {
    private var folder: URL!
    private var record: OwnershipRecord!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        // Claiming has to create the missing folder.
        record = OwnershipRecord(url: folder.appendingPathComponent("Switcher").appendingPathComponent("owner"))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testClaimIsHeldUntilReleased() throws {
        try record.claim(for: "first")
        XCTAssertTrue(record.isHeld(by: "first"))
        XCTAssertFalse(record.isHeldByAnotherCopy(than: "first"))

        record.release("first")
        XCTAssertFalse(record.isHeld(by: "first"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: record.url.path))
    }

    func testQuittingCopyLeavesALaterClaimAlone() throws {
        try record.claim(for: "first")
        try record.claim(for: "second")

        XCTAssertTrue(record.isHeldByAnotherCopy(than: "first"))
        record.release("first")

        XCTAssertTrue(record.isHeld(by: "second"))
    }

    func testMissingRecordDoesNotBelongToAnotherCopy() {
        XCTAssertFalse(record.isHeldByAnotherCopy(than: "first"))
    }

    func testStandardRecordIsNotKeptWhereMacOSDeletesUnusedFiles() {
        let path = OwnershipRecord.standard.url.path

        XCTAssertTrue(path.contains("/Library/Application Support/"), path)
        XCTAssertFalse(path.hasPrefix(NSTemporaryDirectory()), path)
    }
}
