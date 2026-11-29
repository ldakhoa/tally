import BudgetKit
import XCTest

final class TransactionTimeResolverTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!
    private let sgt = TimeZone(identifier: "Asia/Singapore")!

    func testExplicitTimeFormats() {
        XCTAssertEqual(TransactionTimeResolver.explicitMinuteOfDay(in: "Card ending 1234 used at 14:32 on 30 Nov"), 14 * 60 + 32)
        XCTAssertEqual(TransactionTimeResolver.explicitMinuteOfDay(in: "30/11/2026 08:05:59 -150,000 VND"), 8 * 60 + 5)
        XCTAssertEqual(TransactionTimeResolver.explicitMinuteOfDay(in: "On 30 Nov 2026 at 2:07 PM (SGT)"), 14 * 60 + 7)
        XCTAssertEqual(TransactionTimeResolver.explicitMinuteOfDay(in: "12:15am"), 15)
        XCTAssertEqual(TransactionTimeResolver.explicitMinuteOfDay(in: "12:15 p.m."), 12 * 60 + 15)
        XCTAssertEqual(TransactionTimeResolver.explicitMinuteOfDay(in: "GD lúc 21h45 ngày 29/11"), 21 * 60 + 45)
    }

    func testIgnoresNonTimes() {
        XCTAssertNil(TransactionTimeResolver.explicitMinuteOfDay(in: "Spent SGD 1,234.56 at Grab on 30/11/2026"))
        XCTAssertNil(TransactionTimeResolver.explicitMinuteOfDay(in: "Ratio 25:99"))
        XCTAssertNil(TransactionTimeResolver.explicitMinuteOfDay(in: "Ref 123:45"))
        XCTAssertNil(TransactionTimeResolver.explicitMinuteOfDay(in: "13:05 PM"))
    }

    func testTextTimeWinsOverReference() {
        let reference = Date(timeIntervalSince1970: 1_796_000_000) // arbitrary
        XCTAssertEqual(
            TransactionTimeResolver.minuteOfDay(text: "Paid at 09:10", dayKey: "1999-01-01", reference: reference, timeZone: utc),
            9 * 60 + 10
        )
    }

    func testFallsBackToReferenceOnSameDay() throws {
        // 2026-11-30 06:20 UTC == 14:20 SGT
        let reference = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-11-30T06:20:00Z"))
        XCTAssertEqual(
            TransactionTimeResolver.minuteOfDay(text: "Apple Pay S$5.00 Starbucks", dayKey: "2026-11-30", reference: reference, timeZone: sgt),
            14 * 60 + 20
        )
        XCTAssertEqual(
            TransactionTimeResolver.minuteOfDay(text: nil, dayKey: "2026-11-30", reference: reference, timeZone: utc),
            6 * 60 + 20
        )
    }

    func testUnknownWhenReferenceIsDifferentDay() throws {
        let reference = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-11-30T06:20:00Z"))
        XCTAssertNil(
            TransactionTimeResolver.minuteOfDay(text: "Spent 50,000 VND on 28/11", dayKey: "2026-11-28", reference: reference, timeZone: sgt)
        )
    }
}
