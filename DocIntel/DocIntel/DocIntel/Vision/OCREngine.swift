import CoreGraphics
import Foundation
import Vision

/// Normalized rectangle, origin at the TOP-left (Vision uses bottom-left; we flip once here).
struct NormalizedBox: Codable, Hashable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    var midX: Double { x + width / 2 }
    var midY: Double { y + height / 2 }
    var maxX: Double { x + width }
    var maxY: Double { y + height }
    var area: Double { width * height }

    init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    /// Converts a Vision bounding box (normalized, bottom-left origin).
    init(visionRect r: CGRect) {
        self.init(x: Double(r.minX), y: Double(1 - r.maxY), width: Double(r.width), height: Double(r.height))
    }
}

struct OCRLine: Codable, Hashable {
    let text: String
    let confidence: Float
    let box: NormalizedBox
}

struct DetectedBarcode: Codable, Hashable {
    let symbology: String
    let payload: String
    let box: NormalizedBox
}

struct OCRPageResult: Codable {
    let lines: [OCRLine]
    let barcodes: [DetectedBarcode]
    /// Region Vision believes is the document (paper) inside the photo, if any.
    let documentBox: NormalizedBox?
    let documentConfidence: Float
    let imageWidth: Int
    let imageHeight: Int

    /// Lines in reading order (top-to-bottom, then left-to-right).
    var fullText: String { lines.map(\.text).joined(separator: "\n") }
}

/// Wraps Apple Vision: text recognition (OCR), barcode detection and
/// document segmentation, all performed in a single request-handler pass.
final class OCREngine {
    var recognitionLanguages: [String] = ["en-US"]
    var recognitionLevel: VNRequestTextRecognitionLevel = .accurate
    var usesLanguageCorrection = true
    var minimumTextHeight: Float = 0 // 0 = Vision default

    func recognize(_ image: CGImage) throws -> OCRPageResult {
        let textRequest = VNRecognizeTextRequest()
        textRequest.revision = VNRecognizeTextRequestRevision3
        textRequest.recognitionLevel = recognitionLevel
        textRequest.usesLanguageCorrection = usesLanguageCorrection
        textRequest.recognitionLanguages = recognitionLanguages
        textRequest.automaticallyDetectsLanguage = true
        if minimumTextHeight > 0 { textRequest.minimumTextHeight = minimumTextHeight }

        let barcodeRequest = VNDetectBarcodesRequest()
        let documentRequest = VNDetectDocumentSegmentationRequest()

        let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])
        try handler.perform([textRequest, barcodeRequest, documentRequest])

        let lines: [OCRLine] = (textRequest.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return OCRLine(text: text, confidence: candidate.confidence,
                           box: NormalizedBox(visionRect: observation.boundingBox))
        }

        let barcodes: [DetectedBarcode] = (barcodeRequest.results ?? []).compactMap { observation in
            guard let payload = observation.payloadStringValue else { return nil }
            return DetectedBarcode(symbology: observation.symbology.rawValue, payload: payload,
                                   box: NormalizedBox(visionRect: observation.boundingBox))
        }

        let document = documentRequest.results?.max(by: { $0.confidence < $1.confidence })

        return OCRPageResult(lines: Self.readingOrder(lines),
                             barcodes: barcodes,
                             documentBox: document.map { NormalizedBox(visionRect: $0.boundingBox) },
                             documentConfidence: document?.confidence ?? 0,
                             imageWidth: image.width,
                             imageHeight: image.height)
    }

    /// Groups lines into rows (vertical overlap) and sorts rows top-to-bottom,
    /// lines within a row left-to-right.
    static func readingOrder(_ lines: [OCRLine]) -> [OCRLine] {
        let sorted = lines.sorted { $0.box.midY < $1.box.midY }
        var rows: [[OCRLine]] = []
        for line in sorted {
            if let last = rows.last?.last,
               abs(last.box.midY - line.box.midY) < min(last.box.height, line.box.height) * 0.5 {
                rows[rows.count - 1].append(line)
            } else {
                rows.append([line])
            }
        }
        return rows.flatMap { $0.sorted { $0.box.x < $1.box.x } }
    }
}
