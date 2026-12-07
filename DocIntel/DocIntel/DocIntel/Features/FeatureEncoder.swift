import CoreGraphics
import Foundation

/// Fixed-size numeric description of what Vision found on a page.
/// This vector is the second input ("ocr_features") of the MobileViT model.
///
/// IMPORTANT: this encoder is the single source of truth. The dataset builder
/// writes these vectors into manifest.jsonl, and the TensorFlow trainer reads
/// them as-is, so training and on-device inference always match.
/// Bump `version` whenever the layout changes and retrain.
enum FeatureSpec {
    static let version = 1
    static let imageSize = 256
    static let hashBuckets = 1024
    static let gridSide = 16
    static let statCount = 16
    static var featureCount: Int { hashBuckets + gridSide * gridSide + statCount }

    static var json: [String: Any] {
        ["encoder_version": version, "image_size": imageSize, "hash_buckets": hashBuckets,
         "grid_side": gridSide, "stat_count": statCount, "feature_count": featureCount,
         "image_input": "image", "feature_input": "ocr_features"]
    }
}

enum FeatureEncoder {

    /// [hashed bag of words+bigrams (L2-normalized)] + [16x16 text-coverage grid] + [16 layout/data stats]
    static func encode(ocr: OCRPageResult, extracted: ExtractedData) -> [Float] {
        var vector = [Float](repeating: 0, count: FeatureSpec.featureCount)

        // 1) Hashed tokens (signed hashing trick, deterministic FNV-1a).
        let tokens = tokenize(ocr.fullText)
        var counts = [Float](repeating: 0, count: FeatureSpec.hashBuckets)
        func add(_ token: String) {
            let h = fnv1a(token)
            let bucket = Int(h % UInt32(FeatureSpec.hashBuckets))
            counts[bucket] += (h >> 31) == 0 ? 1 : -1
        }
        for (i, t) in tokens.enumerated() {
            add(t)
            if i > 0 { add(tokens[i - 1] + "_" + t) }
        }
        var norm: Float = 0
        for i in counts.indices {
            let c = counts[i]
            counts[i] = (c >= 0 ? 1 : -1) * log1p(abs(c))
            norm += counts[i] * counts[i]
        }
        norm = sqrt(norm)
        for i in counts.indices { vector[i] = norm > 0 ? counts[i] / norm : 0 }

        // 2) Text coverage grid: fraction of each cell covered by OCR line boxes.
        let g = FeatureSpec.gridSide
        let gridOffset = FeatureSpec.hashBuckets
        let cell = 1.0 / Double(g)
        for line in ocr.lines {
            let b = line.box
            let c0 = max(0, Int(b.x / cell)), c1 = min(g - 1, Int(b.maxX / cell))
            let r0 = max(0, Int(b.y / cell)), r1 = min(g - 1, Int(b.maxY / cell))
            guard c0 <= c1, r0 <= r1 else { continue }
            for r in r0...r1 {
                for c in c0...c1 {
                    let ox = max(0, min(b.maxX, Double(c + 1) * cell) - max(b.x, Double(c) * cell))
                    let oy = max(0, min(b.maxY, Double(r + 1) * cell) - max(b.y, Double(r) * cell))
                    let idx = gridOffset + r * g + c
                    vector[idx] = min(1, vector[idx] + Float(ox * oy / (cell * cell)))
                }
            }
        }

        // 3) Layout + extracted-data statistics, each squashed to ~[0, 1].
        let text = ocr.fullText
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        let digits = text.unicodeScalars.filter { CharacterSet.decimalDigits.contains($0) }
        let uppers = text.unicodeScalars.filter { CharacterSet.uppercaseLetters.contains($0) }
        let puncts = text.unicodeScalars.filter { CharacterSet.punctuationCharacters.contains($0) }
        let nonSpace = max(1, text.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }.count)
        let heights = ocr.lines.map { $0.box.height }
        let meanH = heights.isEmpty ? 0 : heights.reduce(0, +) / Double(heights.count)
        let stdH = heights.isEmpty ? 0 : sqrt(heights.map { ($0 - meanH) * ($0 - meanH) }.reduce(0, +) / Double(heights.count))
        let meanConf = ocr.lines.isEmpty ? 0 : ocr.lines.map { Double($0.confidence) }.reduce(0, +) / Double(ocr.lines.count)
        let coverage = min(1, ocr.lines.map { $0.box.area }.reduce(0, +))
        let aspect = ocr.imageHeight > 0 ? Double(ocr.imageWidth) / Double(ocr.imageHeight) : 1

        let stats: [Double] = [
            squash(Double(ocr.lines.count), 100),
            squash(Double(tokens.count), 500),
            meanConf,
            Double(digits.count) / Double(nonSpace),
            letters.isEmpty ? 0 : Double(uppers.count) / Double(letters.count),
            Double(puncts.count) / Double(nonSpace),
            min(1, meanH * 10),
            min(1, stdH * 20),
            coverage,
            squash(Double(extracted.emails.count + extracted.phoneNumbers.count + extracted.urls.count), 5),
            squash(Double(extracted.amounts.count), 10),
            squash(Double(extracted.dates.count), 5),
            squash(Double(extracted.keyValues.count), 20),
            extracted.barcodes.isEmpty ? 0 : 1,
            Double(ocr.documentConfidence),
            min(1, aspect / 2),
        ]
        precondition(stats.count == FeatureSpec.statCount)
        let statOffset = FeatureSpec.hashBuckets + g * g
        for (i, s) in stats.enumerated() { vector[statOffset + i] = Float(s.isFinite ? s : 0) }
        return vector
    }

    /// x / (x + k): monotonic, 0.5 at x == k.
    private static func squash(_ x: Double, _ k: Double) -> Double { x / (x + k) }

    static func tokenize(_ text: String) -> [String] {
        text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .map { token in
                let hasDigit = token.unicodeScalars.contains { CharacterSet.decimalDigits.contains($0) }
                let allDigit = token.unicodeScalars.allSatisfy { CharacterSet.decimalDigits.contains($0) }
                if allDigit { return "<num\(min(token.count, 6))>" }
                if hasDigit { return "<alnum>" }
                return token
            }
    }

    /// 32-bit FNV-1a. (Swift's `hashValue` is randomly seeded per launch, so it can't be used.)
    static func fnv1a(_ s: String) -> UInt32 {
        var hash: UInt32 = 2_166_136_261
        for byte in s.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        return hash
    }

    // MARK: - Image preprocessing shared by dataset export and inference

    /// Aspect-fits the page onto a white square canvas (letterbox), sRGB, 8-bit.
    static func modelImage(from image: CGImage, side: Int = FeatureSpec.imageSize) -> CGImage? {
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        context.interpolationQuality = .high
        let scale = min(Double(side) / Double(image.width), Double(side) / Double(image.height))
        let w = Double(image.width) * scale, h = Double(image.height) * scale
        context.draw(image, in: CGRect(x: (Double(side) - w) / 2, y: (Double(side) - h) / 2, width: w, height: h))
        return context.makeImage()
    }
}
