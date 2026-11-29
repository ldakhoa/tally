import BudgetKit
import Foundation
import XCTest

final class TransactionLinkTests: XCTestCase {
    func testOpensEditableDraftWithCurrencyAndCategory() throws {
        let url = try XCTUnwrap(URL(string: "tally://log?amount=18.50&currency=USD&name=Lunch&category=food"))
        let draft = try XCTUnwrap(TransactionLink.draft(from: url, currency: .sgd))
        XCTAssertEqual(draft.name, "Lunch")
        XCTAssertEqual(draft.amountMajor, 18.5)
        XCTAssertEqual(draft.currencyCode, "USD")
        XCTAssertEqual(draft.category, .food)
    }

    func testDeclinesAnEmptyDraftOrUnsupportedRoute() throws {
        let blank = try XCTUnwrap(URL(string: "tally://log"))
        let settings = try XCTUnwrap(URL(string: "tally://settings"))
        XCTAssertNil(TransactionLink.draft(from: blank, currency: .sgd))
        XCTAssertNil(TransactionLink.draft(from: settings, currency: .sgd))
    }
}
