import XCTest
@testable import LotteryDB

final class LotteryDBTests: XCTestCase {
    func testSchemaVersionIsDeclared() {
        XCTAssertEqual(LotteryDB.schemaVersion, 6)
    }
}
