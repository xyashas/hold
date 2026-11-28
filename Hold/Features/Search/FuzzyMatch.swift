// OWNER: Gemini task 3 (this is Claude's working stub — replace the body, keep the signature).
// Pure Swift: this file is also compiled into the test target, so it must import only Foundation.
import Foundation

enum FuzzyMatch {
    /// Scores how well `query` matches `candidate`. nil = no match; higher = better.
    /// Ranking: prefix > word-start > substring > fuzzy subsequence. Case- and diacritic-insensitive.
    static func score(_ query: String, _ candidate: String) -> Int? {
        let q = query.lowercased()
        let c = candidate.lowercased()
        if q.isEmpty { return 0 }
        if c.hasPrefix(q) { return 300 }
        if c.contains(q) { return 200 }
        return nil
    }
}
