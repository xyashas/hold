// OWNER: Gemini task 3. Integrated by Claude unchanged.
import Foundation
import XCTest

final class FuzzyMatchTests: XCTestCase {
    // MARK: - Empty & No-Match

    func testEmptyQueryReturnsZero() {
        XCTAssertEqual(FuzzyMatch.score("", "Hold"), 0)
        XCTAssertEqual(FuzzyMatch.score("", ""), 0)
        XCTAssertEqual(FuzzyMatch.score("   \t\n ", "Hold"), 0)
    }

    func testNoMatchReturnsNil() {
        XCTAssertNil(FuzzyMatch.score("abc", ""))
        XCTAssertNil(FuzzyMatch.score("holdapp", "hold"))
        XCTAssertNil(FuzzyMatch.score("xyz", "Hello World"))
        XCTAssertNil(FuzzyMatch.score("ba", "ab"))
    }

    // MARK: - Strict Tier Ordering

    func testTierOrderingExactPrefixWordStartSubstringFuzzy() throws {
        let exact = try XCTUnwrap(FuzzyMatch.score("cat", "cat"))
        let prefix = try XCTUnwrap(FuzzyMatch.score("cat", "caterpillar"))
        let wordStart = try XCTUnwrap(FuzzyMatch.score("cat", "wild_cat"))
        let substring = try XCTUnwrap(FuzzyMatch.score("cat", "scatter"))
        let fuzzy = try XCTUnwrap(FuzzyMatch.score("cat", "c_a_t"))

        XCTAssertGreaterThan(exact, prefix)
        XCTAssertGreaterThan(prefix, wordStart)
        XCTAssertGreaterThan(wordStart, substring)
        XCTAssertGreaterThan(substring, fuzzy)
        XCTAssertGreaterThan(fuzzy, 0)
    }

    func testTierOrderingHoldsEvenWithVeryLongCandidates() throws {
        let padding = String(repeating: "x", count: 1_900)
        let prefixLong = try XCTUnwrap(FuzzyMatch.score("hold", "hold" + padding))
        let wordStartShort = try XCTUnwrap(FuzzyMatch.score("hold", "a_hold"))
        let wordStartLong = try XCTUnwrap(FuzzyMatch.score("hold", padding + "_hold"))
        let substringShort = try XCTUnwrap(FuzzyMatch.score("hold", "xhold"))
        let substringLong = try XCTUnwrap(FuzzyMatch.score("hold", padding + "hold"))
        let fuzzyShort = try XCTUnwrap(FuzzyMatch.score("hold", "h_o_l_d"))

        XCTAssertGreaterThan(prefixLong, wordStartShort)
        XCTAssertGreaterThan(wordStartLong, substringShort)
        XCTAssertGreaterThan(substringLong, fuzzyShort)
    }

    // MARK: - Word-Start Boundaries

    func testWordStartSeparatorsAndCamelCase() throws {
        let substring = try XCTUnwrap(FuzzyMatch.score("note", "xnotex"))
        let space = try XCTUnwrap(FuzzyMatch.score("note", "my note"))
        let hyphen = try XCTUnwrap(FuzzyMatch.score("note", "my-note"))
        let underscore = try XCTUnwrap(FuzzyMatch.score("note", "my_note"))
        let slash = try XCTUnwrap(FuzzyMatch.score("note", "docs/note"))
        let dot = try XCTUnwrap(FuzzyMatch.score("note", "app.note"))
        let camel = try XCTUnwrap(FuzzyMatch.score("note", "quickNote"))
        let acronym = try XCTUnwrap(FuzzyMatch.score("parser", "XMLParser"))
        let substringParser = try XCTUnwrap(FuzzyMatch.score("parser", "xparserx"))

        XCTAssertGreaterThan(space, substring)
        XCTAssertGreaterThan(hyphen, substring)
        XCTAssertGreaterThan(underscore, substring)
        XCTAssertGreaterThan(slash, substring)
        XCTAssertGreaterThan(dot, substring)
        XCTAssertGreaterThan(camel, substring)
        XCTAssertGreaterThan(acronym, substringParser)
    }

    func testLaterWordStartBeatsEarlierMidWordSubstring() throws {
        let hasWordStart = try XCTUnwrap(FuzzyMatch.score("foo", "xfoo_foo"))
        let onlySubstring = try XCTUnwrap(FuzzyMatch.score("foo", "xfoo_bar"))
        XCTAssertGreaterThan(hasWordStart, onlySubstring)
    }

    // MARK: - Intra-Tier Ranking

    func testShorterCandidatesScoreHigherWithinTier() throws {
        // Prefix
        XCTAssertGreaterThan(
            try XCTUnwrap(FuzzyMatch.score("doc", "docs")),
            try XCTUnwrap(FuzzyMatch.score("doc", "documentation"))
        )
        // Word-start
        XCTAssertGreaterThan(
            try XCTUnwrap(FuzzyMatch.score("bar", "foo_bar")),
            try XCTUnwrap(FuzzyMatch.score("bar", "foo_bar_extra_long"))
        )
        // Substring
        XCTAssertGreaterThan(
            try XCTUnwrap(FuzzyMatch.score("ell", "hello")),
            try XCTUnwrap(FuzzyMatch.score("ell", "hello_world_extended"))
        )
        // Fuzzy
        XCTAssertGreaterThan(
            try XCTUnwrap(FuzzyMatch.score("abc", "a_b_c")),
            try XCTUnwrap(FuzzyMatch.score("abc", "a_b_c_extra_text"))
        )
    }

    func testFuzzyRewardsContiguityWordStartsAndEarlyMatches() throws {
        // Contiguity
        let contiguousChunks = try XCTUnwrap(FuzzyMatch.score("abcd", "ab_cd"))
        let scattered = try XCTUnwrap(FuzzyMatch.score("abcd", "a_b_c_d"))
        XCTAssertGreaterThan(contiguousChunks, scattered)

        // Word-start hits
        let wordStarts = try XCTUnwrap(FuzzyMatch.score("fm", "FuzzyMatch"))
        let midWord = try XCTUnwrap(FuzzyMatch.score("fm", "foxxmx"))
        XCTAssertGreaterThan(wordStarts, midWord)

        // Early first match
        let early = try XCTUnwrap(FuzzyMatch.score("ab", "a_b_xxxx"))
        let late = try XCTUnwrap(FuzzyMatch.score("ab", "xxxx_a_b"))
        XCTAssertGreaterThan(early, late)

        // Smaller gaps
        let smallGap = try XCTUnwrap(FuzzyMatch.score("ac", "a_c_xxxx"))
        let largeGap = try XCTUnwrap(FuzzyMatch.score("ac", "a_xxxx_c"))
        XCTAssertGreaterThan(smallGap, largeGap)
    }

    // MARK: - Case & Diacritic Folding

    func testCaseAndDiacriticInsensitivity() throws {
        let exact1 = try XCTUnwrap(FuzzyMatch.score("cafe", "Café"))
        let exact2 = try XCTUnwrap(FuzzyMatch.score("CAFÉ", "cafe"))
        XCTAssertEqual(exact1, exact2)

        XCTAssertNotNil(FuzzyMatch.score("resume", "Résumé 2026.pdf"))
        XCTAssertNotNil(FuzzyMatch.score("uber", "Überblick"))
        XCTAssertNotNil(FuzzyMatch.score("naive", "naïve approach"))

        let unicodeCamel = try XCTUnwrap(FuzzyMatch.score("latte", "caféLatte"))
        let unicodeSub = try XCTUnwrap(FuzzyMatch.score("latte", "caféxlatte"))
        XCTAssertGreaterThan(unicodeCamel, unicodeSub)
    }

    // MARK: - Multi-Word Queries

    func testMultiWordQuerySumsIndividualScores() throws {
        let candidate = "Invoice March 2026.pdf"
        let combined = try XCTUnwrap(FuzzyMatch.score("inv mar", candidate))
        let first = try XCTUnwrap(FuzzyMatch.score("inv", candidate))
        let second = try XCTUnwrap(FuzzyMatch.score("mar", candidate))
        XCTAssertEqual(combined, first + second)

        // Order-independent
        let reversed = try XCTUnwrap(FuzzyMatch.score("mar inv", candidate))
        XCTAssertEqual(reversed, combined)

        // Fails if any word misses
        XCTAssertNil(FuzzyMatch.score("inv apr", candidate))
    }

    // MARK: - Performance

    func testPerformanceLongCandidate() {
        let longCandidate = String(repeating: "alpha beta gamma delta ", count: 85) + "invoice_march_2026"
        XCTAssertGreaterThanOrEqual(longCandidate.count, 1_900)

        measure {
            for _ in 0..<200 {
                _ = FuzzyMatch.score("inv mar", longCandidate)
            }
        }
    }

    func testPerformanceRanking2000ItemsBy3Fields() {
        let items: [(String, String, String)] = (0..<2_000).map { i in
            (
                "Document_\(i)_Quarterly_Report",
                "com.example.App\(i % 25)",
                "Notes for project milestone \(i) in March"
            )
        }

        measure {
            var matchedCount = 0
            for item in items {
                let s1 = FuzzyMatch.score("mil mar", item.0)
                let s2 = FuzzyMatch.score("mil mar", item.1)
                let s3 = FuzzyMatch.score("mil mar", item.2)
                if s1 != nil || s2 != nil || s3 != nil {
                    matchedCount += 1
                }
            }
            XCTAssertGreaterThan(matchedCount, 0)
        }
    }
}
