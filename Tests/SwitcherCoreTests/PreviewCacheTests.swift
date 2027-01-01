import XCTest
@testable import SwitcherCore

final class PreviewCacheTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000)

    func testUpdatingOneAppKeepsOtherPreviews() {
        var cache = filledCache()

        XCTAssertEqual(cache.idsNeedingCapture(from: [1, 2], now: start, onlyMissing: true), [])
        cache.store("new 1", for: 1, capturedAt: start)

        XCTAssertEqual(cache.images(for: [1, 2, 3, 4]), [1: "new 1", 2: "2", 3: "3", 4: "4"])
    }

    func testReturnsOnlyRequestedPreviews() {
        XCTAssertEqual(filledCache().images(for: [2, 9]), [2: "2"])
    }

    func testDiscardsPreviewsOfClosedWindows() {
        var cache = filledCache()

        cache.discard(except: [1, 3])

        XCTAssertEqual(cache.images(for: [1, 2, 3, 4]), [1: "1", 3: "3"])
    }

    func testCapturesMissingAndOldPreviews() {
        var cache = filledCache()
        cache.store("new 2", for: 2, capturedAt: start.addingTimeInterval(5))
        let now = start.addingTimeInterval(8)

        XCTAssertEqual(cache.idsNeedingCapture(from: [1, 2, 9], now: now, onlyMissing: false), [1, 9])
        XCTAssertEqual(cache.idsNeedingCapture(from: [1, 2, 9], now: now, onlyMissing: true), [9])
    }

    private func filledCache() -> PreviewCache<Int, String> {
        var cache = PreviewCache<Int, String>(maximumAge: 8)
        for id in 1...4 { cache.store("\(id)", for: id, capturedAt: start) }
        return cache
    }
}
