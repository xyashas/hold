import CoreGraphics
import Foundation
import Vision

/// On-device text and barcode reading for Grab. Nothing leaves the Mac.
enum TextRecognizer {
    struct Result {
        /// Recognised text, in reading order, one visual line per line.
        var text: String
        var lineCount: Int
        /// Payload of the first QR code or barcode in the image, if any.
        var code: String?
    }

    /// Reads text (and any QR code) from `image` off the main thread.
    static func read(_ image: CGImage) async -> Result {
        await withCheckedContinuation { (cont: CheckedContinuation<Result, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                cont.resume(returning: run(image))
            }
        }
    }

    private static func run(_ image: CGImage) -> Result {
        let textRequest = VNRecognizeTextRequest()
        textRequest.recognitionLevel = .accurate
        textRequest.usesLanguageCorrection = true
        textRequest.automaticallyDetectsLanguage = true
        let codeRequest = VNDetectBarcodesRequest()

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([textRequest, codeRequest])
        } catch {
            return Result(text: "", lineCount: 0, code: nil)
        }

        let code = (codeRequest.results ?? []).lazy.compactMap { $0.payloadStringValue }.first

        // Each observation is roughly one line of text. Group the ones that sit on the same
        // baseline (columns, table cells), then read top to bottom, left to right.
        struct Piece { let text: String; let box: CGRect }
        let pieces: [Piece] = (textRequest.results ?? []).compactMap { obs in
            guard let s = obs.topCandidates(1).first?.string, !s.isEmpty else { return nil }
            return Piece(text: s, box: obs.boundingBox)
        }
        let sorted = pieces.sorted { $0.box.midY > $1.box.midY }

        var lines: [[Piece]] = []
        for p in sorted {
            if let last = lines.last, let ref = last.first,
               abs(ref.box.midY - p.box.midY) < min(ref.box.height, p.box.height) * 0.5 {
                lines[lines.count - 1].append(p)
            } else {
                lines.append([p])
            }
        }

        var out: [String] = []
        var previous: CGRect?
        for line in lines {
            let row = line.sorted { $0.box.minX < $1.box.minX }
            let box = row.map(\.box).reduce(row[0].box) { $0.union($1) }
            // A clearly larger gap than the line height means a new paragraph.
            if let prev = previous, prev.minY - box.maxY > box.height * 1.1 { out.append("") }
            out.append(row.map(\.text).joined(separator: "  "))
            previous = box
        }
        return Result(text: out.joined(separator: "\n"), lineCount: lines.count, code: code)
    }
}
