// OWNER: Gemini task 3. Integrated by Claude unchanged.
// Pure Swift: compiled into both the app target and HoldTests, so it imports only Foundation.
import Foundation

enum FuzzyMatch {
    // Strictly separated tier bands (each 100,000 wide; intra-tier adjustments stay within ±49,999).
    private static let exactBase = 500_000
    private static let prefixBase = 400_000
    private static let wordStartBase = 300_000
    private static let substringBase = 200_000
    private static let fuzzyBase = 100_000

    /// Scores how well `query` matches `candidate`. `nil` = no match; higher = better.
    /// Ranking: exact > prefix > word-start > substring > fuzzy subsequence.
    /// Case- and diacritic-insensitive. Multi-word queries sum the score of every word.
    static func score(_ query: String, _ candidate: String) -> Int? {
        let rawTokens = query.split(whereSeparator: \.isWhitespace)
        if rawTokens.isEmpty { return 0 }
        if candidate.isEmpty { return nil }

        var candCopy = candidate
        let candIsASCII = candCopy.withUTF8 { isAllASCII($0) }

        if candIsASCII {
            var queryCopy = query
            let queryIsASCII = queryCopy.withUTF8 { isAllASCII($0) }
            if queryIsASCII {
                return candCopy.withUTF8 { candBuf in
                    var total = 0
                    for token in rawTokens {
                        var tokenStr = String(token)
                        let s: Int? = tokenStr.withUTF8 { qBuf in
                            scoreSingleTokenASCII(query: qBuf, candidate: candBuf)
                        }
                        guard let tokenScore = s else { return nil }
                        total &+= tokenScore
                    }
                    return total
                }
            }
        }

        // Unicode path: fold once for candidate, preserve case on a parallel diacritic-folded view for camelCase.
        let foldedCandStr = candidate.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let foldedCand = Array(foldedCandStr.utf16)
        if foldedCand.isEmpty { return nil }

        let caseCandStr = candidate.folding(options: .diacriticInsensitive, locale: nil)
        let caseCand = Array(caseCandStr.utf16)
        let hasCaseAlignment = caseCand.count == foldedCand.count

        var total = 0
        for token in rawTokens {
            let foldedToken = Array(
                String(token).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).utf16
            )
            if foldedToken.isEmpty { continue }
            guard let tokenScore = scoreSingleTokenUTF16(
                query: foldedToken,
                candidate: foldedCand,
                caseCandidate: hasCaseAlignment ? caseCand : nil
            ) else {
                return nil
            }
            total &+= tokenScore
        }
        return total
    }

    // MARK: - ASCII Fast Path (zero allocation for non-fuzzy & non-matching candidates)

    @inline(__always)
    private static func isAllASCII(_ buf: UnsafeBufferPointer<UInt8>) -> Bool {
        for b in buf where b >= 128 {
            return false
        }
        return true
    }

    @inline(__always)
    private static func asciiLower(_ b: UInt8) -> UInt8 {
        (b >= 65 && b <= 90) ? (b &+ 32) : b
    }

    @inline(__always)
    private static func isASCIISeparator(_ b: UInt8) -> Bool {
        // space, '-', '_', '/', '.', '\t', '\n', '\r'
        b == 32 || b == 45 || b == 95 || b == 47 || b == 46 || b == 9 || b == 10 || b == 13
    }

    @inline(__always)
    private static func isASCIIWordStart(_ buf: UnsafeBufferPointer<UInt8>, at i: Int) -> Bool {
        if i == 0 { return true }
        let prev = buf[i &- 1]
        if isASCIISeparator(prev) { return true }
        let curr = buf[i]
        if prev >= 97 && prev <= 122 && curr >= 65 && curr <= 90 { return true }
        if prev >= 65 && prev <= 90 && curr >= 65 && curr <= 90 && (i &+ 1) < buf.count {
            let next = buf[i &+ 1]
            if next >= 97 && next <= 122 { return true }
        }
        return false
    }

    private static func scoreSingleTokenASCII(
        query q: UnsafeBufferPointer<UInt8>,
        candidate c: UnsafeBufferPointer<UInt8>
    ) -> Int? {
        let m = q.count
        let n = c.count
        if m == 0 { return 0 }
        if m > n { return nil }

        let q0 = asciiLower(q[0])

        // 1. Exact & 2. Prefix
        var prefixMatches = true
        for k in 0..<m {
            if asciiLower(c[k]) != asciiLower(q[k]) {
                prefixMatches = false
                break
            }
        }
        if prefixMatches {
            if m == n {
                return exactBase
            }
            return prefixBase - min(n, 40_000)
        }

        // 3. Word-start & 4. Substring
        let maxStart = n - m
        var firstSubstringIndex = -1
        if maxStart >= 1 {
            var i = 1
            while i <= maxStart {
                if asciiLower(c[i]) == q0 {
                    var matched = true
                    var k = 1
                    while k < m {
                        if asciiLower(c[i &+ k]) != asciiLower(q[k]) {
                            matched = false
                            break
                        }
                        k &+= 1
                    }
                    if matched {
                        if isASCIIWordStart(c, at: i) {
                            return wordStartBase - min(n, 10_000) * 4 - min(i, 4_000)
                        }
                        if firstSubstringIndex == -1 {
                            firstSubstringIndex = i
                        }
                    }
                }
                i &+= 1
            }
        }
        if firstSubstringIndex != -1 {
            return substringBase - min(n, 10_000) * 4 - min(firstSubstringIndex, 4_000)
        }

        // 5. Fuzzy subsequence: forward verify + backward tighten
        var qi = 0
        var endIndex = -1
        for ci in 0..<n {
            if asciiLower(c[ci]) == asciiLower(q[qi]) {
                qi &+= 1
                if qi == m {
                    endIndex = ci
                    break
                }
            }
        }
        guard endIndex != -1 else { return nil }

        var positions = [Int](repeating: 0, count: m)
        qi = m - 1
        var ci = endIndex
        while ci >= 0 && qi >= 0 {
            if asciiLower(c[ci]) == asciiLower(q[qi]) {
                positions[qi] = ci
                qi &-= 1
            }
            ci &-= 1
        }

        return scoreFuzzyPositions(positions, candidateLength: n) { idx in
            isASCIIWordStart(c, at: idx)
        }
    }

    // MARK: - Unicode UTF-16 Path

    @inline(__always)
    private static func isUTF16Separator(_ u: UInt16) -> Bool {
        u == 32 || u == 45 || u == 95 || u == 47 || u == 46 || u == 9 || u == 10 || u == 13
    }

    @inline(__always)
    private static func isUTF16Upper(_ u: UInt16) -> Bool {
        if u < 128 { return u >= 65 && u <= 90 }
        return Unicode.Scalar(u)?.properties.isUppercase ?? false
    }

    @inline(__always)
    private static func isUTF16Lower(_ u: UInt16) -> Bool {
        if u < 128 { return u >= 97 && u <= 122 }
        return Unicode.Scalar(u)?.properties.isLowercase ?? false
    }

    @inline(__always)
    private static func isUTF16WordStart(
        folded: [UInt16],
        caseCandidate: [UInt16]?,
        at i: Int
    ) -> Bool {
        if i == 0 { return true }
        if isUTF16Separator(folded[i &- 1]) { return true }
        guard let cc = caseCandidate else { return false }
        let prev = cc[i &- 1]
        let curr = cc[i]
        if isUTF16Lower(prev) && isUTF16Upper(curr) { return true }
        if isUTF16Upper(prev) && isUTF16Upper(curr) && (i &+ 1) < cc.count && isUTF16Lower(cc[i &+ 1]) {
            return true
        }
        return false
    }

    private static func scoreSingleTokenUTF16(
        query q: [UInt16],
        candidate c: [UInt16],
        caseCandidate: [UInt16]?
    ) -> Int? {
        let m = q.count
        let n = c.count
        if m == 0 { return 0 }
        if m > n { return nil }

        let q0 = q[0]

        // 1. Exact & 2. Prefix
        var prefixMatches = true
        for k in 0..<m {
            if c[k] != q[k] {
                prefixMatches = false
                break
            }
        }
        if prefixMatches {
            if m == n {
                return exactBase
            }
            return prefixBase - min(n, 40_000)
        }

        // 3. Word-start & 4. Substring
        let maxStart = n - m
        var firstSubstringIndex = -1
        if maxStart >= 1 {
            var i = 1
            while i <= maxStart {
                if c[i] == q0 {
                    var matched = true
                    var k = 1
                    while k < m {
                        if c[i &+ k] != q[k] {
                            matched = false
                            break
                        }
                        k &+= 1
                    }
                    if matched {
                        if isUTF16WordStart(folded: c, caseCandidate: caseCandidate, at: i) {
                            return wordStartBase - min(n, 10_000) * 4 - min(i, 4_000)
                        }
                        if firstSubstringIndex == -1 {
                            firstSubstringIndex = i
                        }
                    }
                }
                i &+= 1
            }
        }
        if firstSubstringIndex != -1 {
            return substringBase - min(n, 10_000) * 4 - min(firstSubstringIndex, 4_000)
        }

        // 5. Fuzzy subsequence: forward verify + backward tighten
        var qi = 0
        var endIndex = -1
        for ci in 0..<n {
            if c[ci] == q[qi] {
                qi &+= 1
                if qi == m {
                    endIndex = ci
                    break
                }
            }
        }
        guard endIndex != -1 else { return nil }

        var positions = [Int](repeating: 0, count: m)
        qi = m - 1
        var ci = endIndex
        while ci >= 0 && qi >= 0 {
            if c[ci] == q[qi] {
                positions[qi] = ci
                qi &-= 1
            }
            ci &-= 1
        }

        return scoreFuzzyPositions(positions, candidateLength: n) { idx in
            isUTF16WordStart(folded: c, caseCandidate: caseCandidate, at: idx)
        }
    }

    // MARK: - Fuzzy Subsequence Scoring

    private static func scoreFuzzyPositions(
        _ positions: [Int],
        candidateLength: Int,
        isWordStart: (Int) -> Bool
    ) -> Int {
        var bonus = 0
        var gapPenalty = 0
        var streak = 0

        for i in 0..<positions.count {
            let pos = positions[i]
            if isWordStart(pos) {
                bonus += 24
            }
            if i == 0 {
                if pos == 0 {
                    bonus += 16
                }
            } else {
                let gap = pos - positions[i - 1] - 1
                if gap == 0 {
                    streak += 1
                    bonus += 28 + min(streak, 6) * 8
                } else {
                    streak = 0
                    gapPenalty += gap * 4
                }
            }
        }

        let cappedBonus = min(bonus, 40_000)
        let cappedGapPenalty = min(gapPenalty, 30_000)
        let lateStartPenalty = min(positions[0], 2_000) * 3
        let lengthPenalty = min(candidateLength, 10_000) * 2

        let raw = fuzzyBase + cappedBonus - cappedGapPenalty - lateStartPenalty - lengthPenalty
        return max(1, min(149_999, raw))
    }
}
