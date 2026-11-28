// OWNER: Gemini task 3 (stub test — expand it).
import XCTest

final class FuzzyMatchTests: XCTestCase {
    func testPrefixBeatsSubstring() {
        let prefix = FuzzyMatch.score("inv", "Invoice March")
        let sub = FuzzyMatch.score("inv", "Re: invoice")
        XCTAssertNotNil(prefix)
        XCTAssertNotNil(sub)
        XCTAssertGreaterThan(prefix!, sub!)
    }

    func testNoMatch() {
        XCTAssertNil(FuzzyMatch.score("zzz", "Invoice"))
    }
}
