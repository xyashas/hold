import AppKit
import AVFoundation
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// Progress snapshot emitted while Fit shrinks a file.
struct FitProgress: Sendable {
    let phase: String
    let currentBytes: Int64
    let fraction: Double
}

/// Final outcome of a Fit compression job.
enum FitOutcome: Sendable {
    case alreadyFits(url: URL, bytes: Int64)
    case fitted(outputURL: URL, originalBytes: Int64, finalBytes: Int64, note: String)
    case tooLarge(bestURL: URL?, originalBytes: Int64, bestBytes: Int64, limitBytes: Int64, message: String)
}

/// On-device file compressor that targets an exact byte limit across images, videos, PDFs,
/// and general files/folders. Never modifies or overwrites the original file.
enum FitEngine {
    /// Output directory: `~/Library/Caches/Hold/Fit/`.
    static let cacheDir: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Hold/Fit", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }()

    /// Removes cached Fit outputs older than `maxAgeSeconds` (default 24 hours) so disk usage stays tiny.
    static func pruneOldCache(maxAgeSeconds: TimeInterval = 86_400) {
        let dir = cacheDir
        Task.detached(priority: .background) {
            let fm = FileManager.default
            guard let items = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: []
            ) else { return }
            let cutoff = Date().addingTimeInterval(-maxAgeSeconds)
            for item in items {
                let modified = (try? item.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                if let modified, modified < cutoff {
                    try? fm.removeItem(at: item)
                }
            }
        }
    }

    static func fileSize(of url: URL) -> Int64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            return (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        }
        // Directory: sum file sizes recursively.
        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
               values.isRegularFile == true,
               let size = values.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    /// Shrinks `sourceURL` to fit under `targetBytes`. Cancellable; reports progress via `onProgress`.
    static func fit(
        url sourceURL: URL,
        targetBytes: Int64,
        limitLabel: String,
        onProgress: @escaping @Sendable (FitProgress) -> Void
    ) async throws -> FitOutcome {
        let originalBytes = fileSize(of: sourceURL)
        guard originalBytes > 0 else {
            throw NSError(domain: "app.hold.Fit", code: 1, userInfo: [NSLocalizedDescriptionKey: "Couldn\u{2019}t read file size."])
        }

        if originalBytes <= targetBytes {
            onProgress(FitProgress(phase: "Already fits", currentBytes: originalBytes, fraction: 1.0))
            return .alreadyFits(url: sourceURL, bytes: originalBytes)
        }

        onProgress(FitProgress(phase: "Analyzing\u{2026}", currentBytes: originalBytes, fraction: 0.06))
        try Task.checkCancellation()

        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: sourceURL.path, isDirectory: &isDir)
        guard exists else {
            throw NSError(domain: "app.hold.Fit", code: 2, userInfo: [NSLocalizedDescriptionKey: "File no longer exists."])
        }

        if isDir.boolValue {
            return try await fitByZipping(
                sourceURL: sourceURL,
                originalBytes: originalBytes,
                targetBytes: targetBytes,
                limitLabel: limitLabel,
                onProgress: onProgress
            )
        }

        let ext = sourceURL.pathExtension.lowercased()
        let utType = UTType(filenameExtension: ext)

        if utType?.conforms(to: .image) == true && ext != "svg" {
            return try fitImage(
                sourceURL: sourceURL,
                originalBytes: originalBytes,
                targetBytes: targetBytes,
                limitLabel: limitLabel,
                onProgress: onProgress
            )
        }

        if utType?.conforms(to: .movie) == true || utType?.conforms(to: .video) == true || ["mov", "mp4", "m4v", "avi", "webm"].contains(ext) {
            return try await fitVideo(
                sourceURL: sourceURL,
                originalBytes: originalBytes,
                targetBytes: targetBytes,
                limitLabel: limitLabel,
                onProgress: onProgress
            )
        }

        if utType?.conforms(to: .pdf) == true || ext == "pdf" {
            return try fitPDF(
                sourceURL: sourceURL,
                originalBytes: originalBytes,
                targetBytes: targetBytes,
                limitLabel: limitLabel,
                onProgress: onProgress
            )
        }

        return try await fitByZipping(
            sourceURL: sourceURL,
            originalBytes: originalBytes,
            targetBytes: targetBytes,
            limitLabel: limitLabel,
            onProgress: onProgress
        )
    }

    // MARK: - Images (ImageIO: quality binary search + 0.85 downscale ladder)

    private static func fitImage(
        sourceURL: URL,
        originalBytes: Int64,
        targetBytes: Int64,
        limitLabel: String,
        onProgress: @escaping @Sendable (FitProgress) -> Void
    ) throws -> FitOutcome {
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw NSError(domain: "app.hold.Fit", code: 10, userInfo: [NSLocalizedDescriptionKey: "Couldn\u{2019}t decode image."])
        }

        let hasTransparency = imageHasRealTransparency(cgImage)
        let heicSupported = supportsType(UTType.heic.identifier)
        let targetUTType: UTType = (hasTransparency && heicSupported) ? .heic : .jpeg
        let outExt = targetUTType == .heic ? "heic" : "jpg"

        onProgress(FitProgress(phase: "Tuning quality\u{2026}", currentBytes: originalBytes, fraction: 0.18))
        try Task.checkCancellation()

        var bestData: Data?
        var bestBytes = originalBytes

        func encode(_ image: CGImage, quality: Double, type: UTType) -> Data? {
            let data = NSMutableData()
            guard let dest = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageDestinationLossyCompressionQuality: quality
            ]
            CGImageDestinationAddImage(dest, image, options as CFDictionary)
            guard CGImageDestinationFinalize(dest) else { return nil }
            return data as Data
        }

        // Phase 1: Binary search quality at full native resolution.
        var step = 0
        if let match = try FitMath.binarySearchQuality(
            minQuality: 0.12,
            maxQuality: 0.92,
            iterations: 8,
            targetBytes: targetBytes,
            measure: { q in
                try Task.checkCancellation()
                step += 1
                guard let encoded = encode(cgImage, quality: q, type: targetUTType) else { return Int64.max }
                let len = Int64(encoded.count)
                if len < bestBytes {
                    bestBytes = len
                    bestData = encoded
                }
                if len <= targetBytes {
                    bestData = encoded
                    bestBytes = len
                }
                let frac = min(0.58, 0.18 + Double(step) * 0.045)
                onProgress(FitProgress(phase: "Tuning quality\u{2026}", currentBytes: min(originalBytes, len), fraction: frac))
                return len
            }
        ), let data = encode(cgImage, quality: match.quality, type: targetUTType) {
            let outURL = makeOutputURL(for: sourceURL, extension: outExt)
            try data.write(to: outURL, options: .atomic)
            onProgress(FitProgress(phase: "Done", currentBytes: Int64(data.count), fraction: 1.0))
            let note = hasTransparency && targetUTType == .heic ? "HEIC · kept transparency" : "Same look"
            return .fitted(outputURL: outURL, originalBytes: originalBytes, finalBytes: Int64(data.count), note: note)
        }

        // Phase 2: Downscale in steps of 0.85 + binary search quality at each step.
        let maxDim = max(cgImage.width, cgImage.height)
        let ladder = FitMath.scaleSteps(initialDimension: maxDim, factor: 0.85, minDimension: 320, maxSteps: 10)
        for (idx, dim) in ladder.enumerated() {
            try Task.checkCancellation()
            let progressBase = 0.6 + (Double(idx) / Double(max(1, ladder.count))) * 0.35
            onProgress(FitProgress(phase: "Downscaling to \(dim)px\u{2026}", currentBytes: bestBytes, fraction: progressBase))

            let thumbOpts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: dim,
                kCGImageSourceCreateThumbnailWithTransform: true
            ]
            guard let scaled = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts as CFDictionary) else { continue }

            if let match = try FitMath.binarySearchQuality(
                minQuality: 0.15,
                maxQuality: 0.88,
                iterations: 6,
                targetBytes: targetBytes,
                measure: { q in
                    try Task.checkCancellation()
                    guard let encoded = encode(scaled, quality: q, type: targetUTType) else { return Int64.max }
                    let len = Int64(encoded.count)
                    if len < bestBytes {
                        bestBytes = len
                        bestData = encoded
                    }
                    onProgress(FitProgress(phase: "Downscaling to \(dim)px\u{2026}", currentBytes: min(bestBytes, len), fraction: min(0.95, progressBase + 0.03)))
                    return len
                }
            ), let data = encode(scaled, quality: match.quality, type: targetUTType) {
                let outURL = makeOutputURL(for: sourceURL, extension: outExt)
                try data.write(to: outURL, options: .atomic)
                onProgress(FitProgress(phase: "Done", currentBytes: Int64(data.count), fraction: 1.0))
                let note = hasTransparency && targetUTType == .heic ? "\(scaled.width)×\(scaled.height) HEIC" : "\(scaled.width)×\(scaled.height)"
                return .fitted(outputURL: outURL, originalBytes: originalBytes, finalBytes: Int64(data.count), note: note)
            }
        }

        // Couldn't hit the limit: write best attempt if smaller, and report honestly.
        var bestURL: URL?
        if let bestData, bestBytes < originalBytes {
            let url = makeOutputURL(for: sourceURL, extension: outExt)
            try? bestData.write(to: url, options: .atomic)
            bestURL = url
        }
        return .tooLarge(
            bestURL: bestURL,
            originalBytes: originalBytes,
            bestBytes: bestBytes,
            limitBytes: targetBytes,
            message: "Can\u{2019}t get this under \(limitLabel) without losing too much quality. Try a share link."
        )
    }

    /// Samples the alpha channel on a tiny 32×32 grid so opaque macOS PNG screenshots
    /// (which carry an unused alpha channel) get fast, universal JPEG compression while
    /// genuine transparent logos/cutouts preserve transparency via HEIC.
    private static func imageHasRealTransparency(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .first, .last, .premultipliedFirst, .premultipliedLast:
            break
        default:
            return false
        }
        let sampleSize = 32
        var pixels = [UInt8](repeating: 255, count: sampleSize * sampleSize * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: sampleSize,
            height: sampleSize,
            bitsPerComponent: 8,
            bytesPerRow: sampleSize * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return false
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: sampleSize, height: sampleSize))
        for i in stride(from: 3, to: pixels.count, by: 4) {
            if pixels[i] < 248 { return true }
        }
        return false
    }

    private static func supportsType(_ identifier: String) -> Bool {
        let supported = (CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? []
        return supported.contains(identifier)
    }

    // MARK: - Video (AVAssetWriter with computed bitrate + HEVC + resolution scaling)

    private static func fitVideo(
        sourceURL: URL,
        originalBytes: Int64,
        targetBytes: Int64,
        limitLabel: String,
        onProgress: @escaping @Sendable (FitProgress) -> Void
    ) async throws -> FitOutcome {
        let asset = AVURLAsset(url: sourceURL)
        let durationTime = try await asset.load(.duration)
        let duration = CMTimeGetSeconds(durationTime)
        guard duration.isFinite, duration > 0.1 else {
            return try await fitByZipping(
                sourceURL: sourceURL,
                originalBytes: originalBytes,
                targetBytes: targetBytes,
                limitLabel: limitLabel,
                onProgress: onProgress
            )
        }

        let audioBps = FitMath.audioBitrate(targetBytes: targetBytes, durationSeconds: duration)
        let videoBps = FitMath.videoBitrate(targetBytes: targetBytes, durationSeconds: duration, audioBitrate: audioBps)
        let outURL = makeOutputURL(for: sourceURL, extension: "mp4")
        try? FileManager.default.removeItem(at: outURL)

        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let videoTrack = videoTracks.first else {
            return try await fitVideoWithExportSession(
                asset: asset,
                sourceURL: sourceURL,
                outURL: outURL,
                originalBytes: originalBytes,
                targetBytes: targetBytes,
                limitLabel: limitLabel,
                onProgress: onProgress
            )
        }

        let naturalSize = try await videoTrack.load(.naturalSize)
        let transform = try await videoTrack.load(.preferredTransform)
        let nominalFPS = Double(try await videoTrack.load(.nominalFrameRate))
        let fps = nominalFPS > 1 ? min(nominalFPS, 60) : 30

        // Scale the un-rotated sample buffer dimensions so videoInput.transform preserves orientation without distortion.
        let rawW = max(16, abs(naturalSize.width))
        let rawH = max(16, abs(naturalSize.height))
        let scale = FitMath.recommendedVideoScale(bitrate: videoBps, width: rawW, height: rawH, fps: fps)
        // Video encoders require even pixel dimensions.
        let targetW = max(160, Int((rawW * scale / 2).rounded()) * 2)
        let targetH = max(160, Int((rawH * scale / 2).rounded()) * 2)
        let displayH = Int((abs(naturalSize.applying(transform).height) * scale).rounded())

        onProgress(FitProgress(phase: "Encoding MP4 \(displayH)p\u{2026}", currentBytes: originalBytes, fraction: 0.1))

        do {
            try await transcodeVideo(
                asset: asset,
                videoTrack: videoTrack,
                transform: transform,
                duration: duration,
                fps: fps,
                outputURL: outURL,
                width: targetW,
                height: targetH,
                videoBitrate: videoBps,
                audioBitrate: audioBps,
                originalBytes: originalBytes,
                targetBytes: targetBytes,
                onProgress: onProgress
            )

            var finalBytes = fileSize(of: outURL)
            var finalDisplayH = displayH
            var finalScale = scale

            // If hardware VBR overshot the target limit, run a fast corrective second pass
            // scaled down by the measured overshoot ratio so Discord / Gmail limits reliably land under target.
            if finalBytes > targetBytes && finalBytes > 0 {
                let ratio = (Double(targetBytes) / Double(finalBytes)) * 0.78
                let retryBps = max(120_000, Int(Double(videoBps) * ratio))
                let retryScale = min(scale * 0.82, FitMath.recommendedVideoScale(bitrate: retryBps, width: rawW, height: rawH, fps: fps))
                let retryW = max(160, Int((rawW * retryScale / 2).rounded()) * 2)
                let retryH = max(160, Int((rawH * retryScale / 2).rounded()) * 2)
                let retryDisplayH = Int((abs(naturalSize.applying(transform).height) * retryScale).rounded())
                let retryURL = cacheDir.appendingPathComponent(".fit-retry-\(UUID().uuidString).mp4")
                try? FileManager.default.removeItem(at: retryURL)

                onProgress(FitProgress(phase: "Tightening to \(limitLabel)\u{2026}", currentBytes: finalBytes, fraction: 0.65))
                if (try? await transcodeVideo(
                    asset: asset,
                    videoTrack: videoTrack,
                    transform: transform,
                    duration: duration,
                    fps: fps,
                    outputURL: retryURL,
                    width: retryW,
                    height: retryH,
                    videoBitrate: retryBps,
                    audioBitrate: min(audioBps, 64_000),
                    originalBytes: finalBytes,
                    targetBytes: targetBytes,
                    onProgress: onProgress
                )) != nil {
                    let retryBytes = fileSize(of: retryURL)
                    if retryBytes > 0 && retryBytes < finalBytes {
                        try? FileManager.default.removeItem(at: outURL)
                        try? FileManager.default.moveItem(at: retryURL, to: outURL)
                        finalBytes = retryBytes
                        finalDisplayH = retryDisplayH
                        finalScale = retryScale
                    } else {
                        try? FileManager.default.removeItem(at: retryURL)
                    }
                }
            }

            if finalBytes > 0 && finalBytes <= targetBytes {
                onProgress(FitProgress(phase: "Done", currentBytes: finalBytes, fraction: 1.0))
                let note = finalScale < 0.99 ? "MP4 · \(finalDisplayH)p" : "MP4 · Same resolution"
                return .fitted(outputURL: outURL, originalBytes: originalBytes, finalBytes: finalBytes, note: note)
            }
            if finalBytes > 0 && finalBytes < originalBytes {
                return .tooLarge(
                    bestURL: outURL,
                    originalBytes: originalBytes,
                    bestBytes: finalBytes,
                    limitBytes: targetBytes,
                    message: "Got down to \(FitMath.formattedSize(finalBytes)), still above \(limitLabel). Try a share link."
                )
            }
        } catch is CancellationError {
            try? FileManager.default.removeItem(at: outURL)
            throw CancellationError()
        } catch {
            try? FileManager.default.removeItem(at: outURL)
            // Fallback to AVAssetExportSession if custom reader/writer fails on an unusual container.
            return try await fitVideoWithExportSession(
                asset: asset,
                sourceURL: sourceURL,
                outURL: outURL,
                originalBytes: originalBytes,
                targetBytes: targetBytes,
                limitLabel: limitLabel,
                onProgress: onProgress
            )
        }

        return .tooLarge(
            bestURL: nil,
            originalBytes: originalBytes,
            bestBytes: originalBytes,
            limitBytes: targetBytes,
            message: "Can\u{2019}t get this video under \(limitLabel) without losing quality. Try a share link."
        )
    }

    private static func transcodeVideo(
        asset: AVURLAsset,
        videoTrack: AVAssetTrack,
        transform: CGAffineTransform,
        duration: Double,
        fps: Double,
        outputURL: URL,
        width: Int,
        height: Int,
        videoBitrate: Int,
        audioBitrate: Int,
        originalBytes: Int64,
        targetBytes: Int64,
        onProgress: @escaping @Sendable (FitProgress) -> Void
    ) async throws {
        let reader = try AVAssetReader(asset: asset)
        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true

        let videoReaderSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        ]
        let videoOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: videoReaderSettings)
        videoOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(videoOutput) else {
            throw NSError(domain: "app.hold.Fit", code: 20, userInfo: [NSLocalizedDescriptionKey: "Cannot read video track."])
        }
        reader.add(videoOutput)

        let videoWriterSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoScalingModeKey: AVVideoScalingModeResizeAspectFill,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: videoBitrate,
                AVVideoMaxKeyFrameIntervalKey: Int(max(30, fps * 2)),
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ]
        ]
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoWriterSettings)
        videoInput.expectsMediaDataInRealTime = false
        videoInput.transform = transform
        guard writer.canAdd(videoInput) else {
            throw NSError(domain: "app.hold.Fit", code: 21, userInfo: [NSLocalizedDescriptionKey: "Cannot write video track."])
        }
        writer.add(videoInput)

        // Audio track (optional)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        var audioOutput: AVAssetReaderTrackOutput?
        var audioInput: AVAssetWriterInput?
        if let audioTrack = audioTracks.first {
            let aOut = AVAssetReaderTrackOutput(
                track: audioTrack,
                outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM]
            )
            aOut.alwaysCopiesSampleData = false
            let aIn = AVAssetWriterInput(
                mediaType: .audio,
                outputSettings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVEncoderBitRateKey: audioBitrate,
                    AVSampleRateKey: 44_100,
                    AVNumberOfChannelsKey: 2
                ]
            )
            aIn.expectsMediaDataInRealTime = false
            if reader.canAdd(aOut), writer.canAdd(aIn) {
                reader.add(aOut)
                writer.add(aIn)
                audioOutput = aOut
                audioInput = aIn
            }
        }

        guard reader.startReading(), writer.startWriting() else {
            throw reader.error ?? writer.error ?? NSError(domain: "app.hold.Fit", code: 22)
        }
        writer.startSession(atSourceTime: .zero)

        let videoQueue = DispatchQueue(label: "app.hold.fit.video")
        let audioQueue = DispatchQueue(label: "app.hold.fit.audio")
        final class CancelFlag: @unchecked Sendable {
            private let lock = NSLock()
            private var value = false
            var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return value }
            func cancel() { lock.lock(); value = true; lock.unlock() }
        }
        let cancelFlag = CancelFlag()

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let group = DispatchGroup()

                group.enter()
                videoInput.requestMediaDataWhenReady(on: videoQueue) {
                    while videoInput.isReadyForMoreMediaData {
                        if reader.status != .reading || cancelFlag.isCancelled {
                            videoInput.markAsFinished()
                            group.leave()
                            return
                        }
                        if let sample = videoOutput.copyNextSampleBuffer() {
                            let pts = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample))
                            if pts.isFinite && duration > 0 {
                                let frac = max(0, min(0.95, pts / duration))
                                let estBytes = Int64(Double(originalBytes) * (1 - frac) + Double(targetBytes) * 0.92 * frac)
                                onProgress(FitProgress(
                                    phase: "Encoding video\u{2026} \(Int(frac * 100))%",
                                    currentBytes: max(1, estBytes),
                                    fraction: 0.1 + frac * 0.86
                                ))
                            }
                            if !videoInput.append(sample) {
                                videoInput.markAsFinished()
                                group.leave()
                                return
                            }
                        } else {
                            videoInput.markAsFinished()
                            group.leave()
                            return
                        }
                    }
                }

                if let aOut = audioOutput, let aIn = audioInput {
                    group.enter()
                    aIn.requestMediaDataWhenReady(on: audioQueue) {
                        while aIn.isReadyForMoreMediaData {
                            if reader.status != .reading || cancelFlag.isCancelled {
                                aIn.markAsFinished()
                                group.leave()
                                return
                            }
                            if let sample = aOut.copyNextSampleBuffer() {
                                if !aIn.append(sample) {
                                    aIn.markAsFinished()
                                    group.leave()
                                    return
                                }
                            } else {
                                aIn.markAsFinished()
                                group.leave()
                                return
                            }
                        }
                    }
                }

                group.notify(queue: DispatchQueue.global(qos: .userInitiated)) {
                    if cancelFlag.isCancelled {
                        reader.cancelReading()
                        writer.cancelWriting()
                        continuation.resume(throwing: CancellationError())
                        return
                    }
                    writer.finishWriting {
                        if writer.status == .completed {
                            continuation.resume()
                        } else {
                            continuation.resume(throwing: writer.error ?? NSError(domain: "app.hold.Fit", code: 23))
                        }
                    }
                }
            }
        } onCancel: {
            cancelFlag.cancel()
            reader.cancelReading()
            writer.cancelWriting()
        }
    }

    private static func fitVideoWithExportSession(
        asset: AVURLAsset,
        sourceURL: URL,
        outURL: URL,
        originalBytes: Int64,
        targetBytes: Int64,
        limitLabel: String,
        onProgress: @escaping @Sendable (FitProgress) -> Void
    ) async throws -> FitOutcome {
        let presets = [AVAssetExportPresetMediumQuality, AVAssetExportPresetLowQuality]
        for preset in presets {
            try Task.checkCancellation()
            try? FileManager.default.removeItem(at: outURL)
            guard let session = AVAssetExportSession(asset: asset, presetName: preset) else { continue }
            session.outputURL = outURL
            session.outputFileType = .mp4
            session.shouldOptimizeForNetworkUse = true
            session.fileLengthLimit = targetBytes
            onProgress(FitProgress(phase: "Exporting video\u{2026}", currentBytes: originalBytes, fraction: 0.4))
            await session.export()
            if session.status == .completed {
                let finalBytes = fileSize(of: outURL)
                if finalBytes > 0 && finalBytes <= targetBytes {
                    onProgress(FitProgress(phase: "Done", currentBytes: finalBytes, fraction: 1.0))
                    return .fitted(outputURL: outURL, originalBytes: originalBytes, finalBytes: finalBytes, note: "Compressed MP4")
                }
            }
        }
        let finalBytes = fileSize(of: outURL)
        return .tooLarge(
            bestURL: finalBytes > 0 ? outURL : nil,
            originalBytes: originalBytes,
            bestBytes: finalBytes > 0 ? finalBytes : originalBytes,
            limitBytes: targetBytes,
            message: "Can\u{2019}t get this video under \(limitLabel) without losing quality. Try a share link."
        )
    }

    // MARK: - PDF (PDFKit + CoreGraphics: vector pass, then adaptive DPI + JPEG downsample)

    private static func fitPDF(
        sourceURL: URL,
        originalBytes: Int64,
        targetBytes: Int64,
        limitLabel: String,
        onProgress: @escaping @Sendable (FitProgress) -> Void
    ) throws -> FitOutcome {
        guard let doc = PDFDocument(url: sourceURL), doc.pageCount > 0 else {
            throw NSError(domain: "app.hold.Fit", code: 30, userInfo: [NSLocalizedDescriptionKey: "Couldn\u{2019}t open PDF."])
        }

        let pageCount = doc.pageCount
        var bestData: Data?
        var bestBytes = originalBytes

        // Step 1: Clean vector re-write (strips bloat/incremental saves while keeping text 100% vector).
        onProgress(FitProgress(phase: "Optimizing PDF\u{2026}", currentBytes: originalBytes, fraction: 0.15))
        if let vectorData = try renderVectorPDF(doc: doc), Int64(vectorData.count) < bestBytes {
            bestBytes = Int64(vectorData.count)
            bestData = vectorData
            onProgress(FitProgress(phase: "Optimizing PDF\u{2026}", currentBytes: bestBytes, fraction: 0.25))
            if bestBytes <= targetBytes {
                let outURL = makeOutputURL(for: sourceURL, extension: "pdf")
                try vectorData.write(to: outURL, options: .atomic)
                onProgress(FitProgress(phase: "Done", currentBytes: bestBytes, fraction: 1.0))
                return .fitted(outputURL: outURL, originalBytes: originalBytes, finalBytes: bestBytes, note: "Vector · Same look")
            }
        }

        // Step 2: Progressive DPI + JPEG compression passes for heavy/scanned PDFs.
        let tiers: [(dpi: CGFloat, quality: CGFloat, label: String)] = [
            (150, 0.78, "150 DPI"),
            (120, 0.65, "120 DPI"),
            (96, 0.54, "96 DPI"),
            (72, 0.42, "72 DPI"),
            (60, 0.34, "60 DPI"),
        ]

        for (idx, tier) in tiers.enumerated() {
            try Task.checkCancellation()
            let baseFrac = 0.28 + (Double(idx) / Double(tiers.count)) * 0.68
            onProgress(FitProgress(phase: "Compressing PDF (\(tier.label))\u{2026}", currentBytes: bestBytes, fraction: baseFrac))

            if let data = try renderCompressedPDF(
                doc: doc,
                dpi: tier.dpi,
                jpegQuality: tier.quality,
                onPage: { pageIdx in
                    let p = baseFrac + (Double(pageIdx + 1) / Double(max(1, pageCount))) * (0.68 / Double(tiers.count))
                    onProgress(FitProgress(
                        phase: "Compressing page \(pageIdx + 1)/\(pageCount)\u{2026}",
                        currentBytes: bestBytes,
                        fraction: min(0.96, p)
                    ))
                }
            ) {
                let len = Int64(data.count)
                if len < bestBytes {
                    bestBytes = len
                    bestData = data
                }
                if len <= targetBytes {
                    let outURL = makeOutputURL(for: sourceURL, extension: "pdf")
                    try data.write(to: outURL, options: .atomic)
                    onProgress(FitProgress(phase: "Done", currentBytes: len, fraction: 1.0))
                    return .fitted(outputURL: outURL, originalBytes: originalBytes, finalBytes: len, note: "\(pageCount)p · \(tier.label)")
                }
            }
        }

        var bestURL: URL?
        if let bestData, bestBytes < originalBytes {
            let url = makeOutputURL(for: sourceURL, extension: "pdf")
            try? bestData.write(to: url, options: .atomic)
            bestURL = url
        }
        return .tooLarge(
            bestURL: bestURL,
            originalBytes: originalBytes,
            bestBytes: bestBytes,
            limitBytes: targetBytes,
            message: "Can\u{2019}t get this PDF under \(limitLabel) without losing readability. Try a share link."
        )
    }

    private static func renderVectorPDF(doc: PDFDocument) throws -> Data? {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: nil, nil) else { return nil }
        for i in 0..<doc.pageCount {
            try Task.checkCancellation()
            guard let page = doc.page(at: i) else { continue }
            var box = page.bounds(for: .mediaBox)
            ctx.beginPage(mediaBox: &box)
            page.draw(with: .mediaBox, to: ctx)
            ctx.endPage()
        }
        ctx.closePDF()
        return data as Data
    }

    private static func renderCompressedPDF(
        doc: PDFDocument,
        dpi: CGFloat,
        jpegQuality: CGFloat,
        onPage: (Int) -> Void
    ) throws -> Data? {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: nil, nil) else { return nil }

        let scale = dpi / 72.0
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        for i in 0..<doc.pageCount {
            try Task.checkCancellation()
            guard let page = doc.page(at: i) else { continue }
            var box = page.bounds(for: .mediaBox)
            let pixelW = max(1, Int((box.width * scale).rounded()))
            let pixelH = max(1, Int((box.height * scale).rounded()))

            ctx.beginPage(mediaBox: &box)
            if let bitmap = CGContext(
                data: nil,
                width: pixelW,
                height: pixelH,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) {
                bitmap.setFillColor(NSColor.white.cgColor)
                bitmap.fill(CGRect(x: 0, y: 0, width: pixelW, height: pixelH))
                bitmap.scaleBy(x: scale, y: scale)
                bitmap.translateBy(x: -box.origin.x, y: -box.origin.y)
                page.draw(with: .mediaBox, to: bitmap)

                if let cgImg = bitmap.makeImage(),
                   let jpeg = jpegData(from: cgImg, quality: jpegQuality),
                   let provider = CGDataProvider(data: jpeg as CFData),
                   let compressedImg = CGImage(
                    jpegDataProviderSource: provider,
                    decode: nil,
                    shouldInterpolate: true,
                    intent: .defaultIntent
                   ) {
                    ctx.draw(compressedImg, in: box)
                } else {
                    page.draw(with: .mediaBox, to: ctx)
                }
            } else {
                page.draw(with: .mediaBox, to: ctx)
            }
            ctx.endPage()
            onPage(i)
        }

        ctx.closePDF()
        return data as Data
    }

    private static func jpegData(from image: CGImage, quality: CGFloat) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }

    // MARK: - General Files / Folders (NSFileCoordinator .forUploading zip)

    private static func fitByZipping(
        sourceURL: URL,
        originalBytes: Int64,
        targetBytes: Int64,
        limitLabel: String,
        onProgress: @escaping @Sendable (FitProgress) -> Void
    ) async throws -> FitOutcome {
        onProgress(FitProgress(phase: "Compressing archive\u{2026}", currentBytes: originalBytes, fraction: 0.35))
        try Task.checkCancellation()

        let outURL = makeOutputURL(for: sourceURL, extension: "zip")
        try? FileManager.default.removeItem(at: outURL)

        var coordError: NSError?
        var copyError: Error?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: sourceURL, options: .forUploading, error: &coordError) { zipURL in
            do {
                try FileManager.default.copyItem(at: zipURL, to: outURL)
            } catch {
                copyError = error
            }
        }
        if let err = coordError ?? copyError {
            throw err
        }

        let zippedBytes = fileSize(of: outURL)
        onProgress(FitProgress(phase: "Done", currentBytes: zippedBytes, fraction: 1.0))

        if zippedBytes > 0 && zippedBytes <= targetBytes {
            return .fitted(outputURL: outURL, originalBytes: originalBytes, finalBytes: zippedBytes, note: "Zipped")
        }
        return .tooLarge(
            bestURL: zippedBytes > 0 && zippedBytes < originalBytes ? outURL : nil,
            originalBytes: originalBytes,
            bestBytes: zippedBytes > 0 ? zippedBytes : originalBytes,
            limitBytes: targetBytes,
            message: "Can\u{2019}t get this under \(limitLabel) without losing quality. Try a share link."
        )
    }

    // MARK: - Output Naming

    private static func makeOutputURL(for sourceURL: URL, extension ext: String) -> URL {
        let stem = sourceURL.deletingPathExtension().lastPathComponent
        let safeStem = stem.isEmpty ? "File" : stem
        let fm = FileManager.default
        let base = cacheDir.appendingPathComponent("\(safeStem) (fit).\(ext)")
        if !fm.fileExists(atPath: base.path) {
            return base
        }
        for n in 2...99 {
            let candidate = cacheDir.appendingPathComponent("\(safeStem) (fit \(n)).\(ext)")
            if !fm.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return cacheDir.appendingPathComponent("\(safeStem) (fit \(UUID().uuidString.prefix(6))).\(ext)")
    }
}
