import XCTest
import AccountPeerContextItem

// OwpenGram: the account switcher's grouping by server (Android's MainTabsActivity.openAccountSelector order).
final class OwpengramAccountSwitcherGroupingTests: XCTestCase {
    func testGroupsAreAlphabeticalIgnoringCaseAndKeepTheirOrder() {
        let groups = owpengramGroupByServer([
            (server: "Telegram", value: 1),
            (server: "OwpenGram", value: 2),
            (server: "Telegram", value: 3),
            (server: "my server", value: 4),
            (server: "OwpenGram", value: 5)
        ])
        XCTAssertEqual(groups.map { $0.server }, ["my server", "OwpenGram", "Telegram"])
        XCTAssertEqual(groups.map { $0.values }, [[4], [2, 5], [1, 3]])
    }

    func testNamesDifferingOnlyInCaseStayApartInTheirOrder() {
        let groups = owpengramGroupByServer([
            (server: "b", value: 1),
            (server: "B", value: 2),
            (server: "a", value: 3)
        ])
        XCTAssertEqual(groups.map { $0.server }, ["a", "b", "B"])
    }

    func testNoAccountsNoGroups() {
        let groups = owpengramGroupByServer([(server: String, value: Int)]())
        XCTAssertTrue(groups.isEmpty)
    }
}
