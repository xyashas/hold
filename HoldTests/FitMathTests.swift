import Foundation
import XCTest

final class FitMathTests: XCTestCase {
    // MARK: - Quality Binary Search

    func testBinarySearchFindsHighestQualityUnderLimit() {
        // Synthetic monotonic model: size(q) = 20_000_000 * q^2
        let target: Int64 = 10_000_000
        let result = FitMath.binarySearchQuality(
            minQuality: 0.08,
            maxQuality: 0.94,
            iterations: 10,
            targetBytes: target
        ) { q in
            Int64((20_000_000.0 * q * q).rounded())
        }

        XCTAssertNotNil(result)
        if let result {
            XCTAssertLessThanOrEqual(result.bytes, target)
            // sqrt(0.5) ≈ 0.7071 -> should converge very close to 0.707
            XCTAssertGreaterThan(result.quality, 0.69)
            XCTAssertLessThanOrEqual(result.quality, 0.71)
        }
    }

    func testBinarySearchReturnsMaxQualityWhenAlreadyFits() {
        let result = FitMath.binarySearchQuality(
            minQuality: 0.1,
            maxQuality: 0.92,
            iterations: 8,
            targetBytes: 10_000_000
        ) { _ in 3_000_000 }

        XCTAssertEqual(result?.quality, 0.92)
        XCTAssertEqual(result?.bytes, 3_000_000)
    }

    func testBinarySearchReturnsNilWhenEvenMinQualityExceedsTarget() {
        let result = FitMath.binarySearchQuality(
            minQuality: 0.1,
            maxQuality: 0.92,
            iterations: 8,
            targetBytes: 1_000_000
        ) { q in Int64(5_000_000 + q * 10_000_000) }

        XCTAssertNil(result)
    }

    // MARK: - Video Bitrate & Resolution Scaling

    func testVideoBitrateRespectsFormulaAndSafetyMargin() {
        // 10 MB target, 60 s duration, 128 kbps audio, 5% safety margin:
        // usableBits = 10_000_000 * 8 * 0.95 = 76_000_000 bits
        // totalBps = 76_000_000 / 60 = 1_266_666 bps
        // videoBps = 1_266_666 - 128_000 = 1_138_666 bps
        let bps = FitMath.videoBitrate(
            targetBytes: 10_000_000,
            durationSeconds: 60,
            audioBitrate: 128_000,
            safetyMargin: 0.05
        )
        XCTAssertEqual(bps, 1_138_666)
    }

    func testVideoBitrateClampsToMinimumFloorForHugeDuration() {
        let bps = FitMath.videoBitrate(targetBytes: 2_000_000, durationSeconds: 3600, audioBitrate: 128_000)
        XCTAssertEqual(bps, 120_000)
    }

    func testRecommendedVideoScaleKeepsNativeWhenBitrateHealthy() {
        // 1080p @ 30fps with 5 Mbps -> bpp ≈ 0.08 > 0.065 -> scale 1.0
        let scale = FitMath.recommendedVideoScale(bitrate: 5_000_000, width: 1920, height: 1080, fps: 30)
        XCTAssertEqual(scale, 1.0)
    }

    func testRecommendedVideoScaleDownscalesWhenBitrateStarved() {
        // 4K @ 30fps squeezed into 1 Mbps -> should scale down substantially
        let scale = FitMath.recommendedVideoScale(bitrate: 1_000_000, width: 3840, height: 2160, fps: 30)
        XCTAssertLessThan(scale, 0.5)
        XCTAssertGreaterThanOrEqual(scale, 0.25)
    }

    // MARK: - Downscale Ladder

    func testImageDownscaleLadderStepsByFactor() {
        let steps = FitMath.scaleSteps(initialDimension: 4000, factor: 0.85, minDimension: 500, maxSteps: 10)
        XCTAssertFalse(steps.isEmpty)
        XCTAssertEqual(steps.first, 3400)
        for i in 1..<steps.count {
            XCTAssertLessThan(steps[i], steps[i - 1])
            XCTAssertGreaterThanOrEqual(steps[i], 500)
        }
    }

    // MARK: - App Presets & Auto-Detection

    func testPresetCatalogIntegrity() {
        XCTAssertGreaterThanOrEqual(FitPreset.all.count, 25)
        let uniqueIDs = Set(FitPreset.all.map(\.id))
        XCTAssertEqual(uniqueIDs.count, FitPreset.all.count, "Preset IDs must be unique")
        for preset in FitPreset.all {
            XCTAssertGreaterThan(preset.limitBytes, 0)
            XCTAssertFalse(preset.name.isEmpty)
            XCTAssertFalse(preset.shortLimit.isEmpty)
        }
        for category in FitCategory.allCases {
            XCTAssertTrue(FitPreset.all.contains { $0.category == category }, "Missing presets for \(category)")
        }
    }

    func testFrontmostAppDetectionByBundleIDAndBrowserTitle() {
        XCTAssertEqual(FitMath.presetForFrontmostApp(bundleID: "com.hnc.Discord", windowTitle: nil)?.id, "discord")
        XCTAssertEqual(FitMath.presetForFrontmostApp(bundleID: "com.apple.mail", windowTitle: nil)?.id, "apple-mail")
        XCTAssertEqual(FitMath.presetForFrontmostApp(bundleID: "com.tinyspeck.slackmacgap", windowTitle: nil)?.id, "slack")
        XCTAssertEqual(FitMath.presetForFrontmostApp(bundleID: "notion.id", windowTitle: nil)?.id, "notion")
        // Browser tab title detection
        XCTAssertEqual(
            FitMath.presetForFrontmostApp(bundleID: "com.google.Chrome", windowTitle: "Inbox (3) - Gmail")?.id,
            "gmail"
        )
        XCTAssertEqual(
            FitMath.presetForFrontmostApp(bundleID: "com.apple.Safari", windowTitle: "xyashas/hold · GitHub")?.id,
            "github"
        )
        XCTAssertNil(FitMath.presetForFrontmostApp(bundleID: "com.apple.finder", windowTitle: "Desktop"))
    }

    func testFormattedSizeAndSavingsPercent() {
        XCTAssertEqual(FitMath.formattedSize(48_200_000), "48.2 MB")
        XCTAssertEqual(FitMath.formattedSize(9_600_000), "9.6 MB")
        XCTAssertEqual(FitMath.formattedSize(840_000), "840 KB")
        XCTAssertEqual(FitMath.formattedSize(1_500_000_000), "1.50 GB")
        XCTAssertEqual(FitMath.formattedSize(0), "0 B")
        XCTAssertEqual(FitMath.formattedSize(-42), "0 B")
        XCTAssertEqual(FitMath.formattedSize(999), "999 B")
        XCTAssertEqual(FitMath.savingsPercent(original: 50_000_000, final: 10_000_000), 80)
        XCTAssertEqual(FitMath.savingsPercent(original: 10_000_000, final: 10_000_000), 0)
        XCTAssertEqual(FitMath.savingsPercent(original: 0, final: 1_000), 0)
        XCTAssertEqual(FitMath.savingsPercent(original: 10_000, final: 12_000), 0)
        XCTAssertEqual(FitMath.savingsPercent(original: 100_000_000, final: 1), 99)
    }

    func testCustomPresetClampingAndFormatting() {
        let tooSmall = FitPreset.custom(mb: 0.1)
        XCTAssertEqual(tooSmall.limitMB, 0.5)
        XCTAssertEqual(tooSmall.shortLimit, "0.5 MB")

        let tooBig = FitPreset.custom(mb: 9999)
        XCTAssertEqual(tooBig.limitMB, 4096)

        let exact = FitPreset.custom(mb: 15)
        XCTAssertEqual(exact.shortLimit, "15 MB")
        XCTAssertEqual(exact.limitBytes, 15_000_000)

        let fractional = FitPreset.custom(mb: 7.5)
        XCTAssertEqual(fractional.shortLimit, "7.5 MB")
        XCTAssertEqual(fractional.limitBytes, 7_500_000)
    }

    func testFeaturedAndMorePresetsPartitionAllPresetsCleanly() {
        let featuredIDs = Set(FitPreset.featured.map(\.id))
        let moreIDs = Set(FitPreset.morePresets.map(\.id))
        let allIDs = Set(FitPreset.all.map(\.id))

        XCTAssertEqual(FitPreset.featured.count, 7)
        XCTAssertTrue(featuredIDs.isDisjoint(with: moreIDs))
        XCTAssertEqual(featuredIDs.union(moreIDs), allIDs)
    }

    func testAudioBitrateTiersAndInvalidVideoGuards() {
        XCTAssertEqual(FitMath.audioBitrate(targetBytes: 2_000_000, durationSeconds: 60), 64_000)
        XCTAssertEqual(FitMath.audioBitrate(targetBytes: 5_000_000, durationSeconds: 60), 96_000)
        XCTAssertEqual(FitMath.audioBitrate(targetBytes: 25_000_000, durationSeconds: 60), 128_000)
        XCTAssertEqual(FitMath.videoBitrate(targetBytes: 0, durationSeconds: 60), 500_000)
        XCTAssertEqual(FitMath.videoBitrate(targetBytes: 10_000_000, durationSeconds: 0), 500_000)
    }
}
