import CoreML
import Foundation

/// Example Swift helper for running `Basic8KLanguageModel.mlmodel` on macOS / iOS.
/// Drag `Basic8KLanguageModel.mlmodel` into your Xcode project (or compile via `MLModel.compileModel(at:)`).
struct Basic8KGenerator {
    let model: MLModel
    let idToChar: [String]
    let charToId: [String: Int32]
    let contextLength: Int
    let padId: Int32 = 0

    init(modelURL: URL) throws {
        let compiledURL = try MLModel.compileModel(at: modelURL)
        self.model = try MLModel(contentsOf: compiledURL)

        guard
            let userMeta = model.modelDescription.metadata[.creatorDefinedKey] as? [String: String],
            let vocabJSON = userMeta["vocab_json"],
            let vocabData = vocabJSON.data(using: .utf8),
            let parsed = try JSONSerialization.jsonObject(with: vocabData) as? [String: Any],
            let idToChar = parsed["id_to_char"] as? [String]
        else {
            throw NSError(
                domain: "Basic8KGenerator",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Missing embedded vocab_json in .mlmodel metadata."]
            )
        }

        self.idToChar = idToChar
        var lookup: [String: Int32] = [:]
        for (idx, ch) in idToChar.enumerated() {
            lookup[ch] = Int32(idx)
        }
        self.charToId = lookup
        self.contextLength = Int(userMeta["context_length"] ?? "64") ?? 64
    }

    func encode(_ text: String) -> [Int32] {
        text.compactMap { charToId[String($0)] }
    }

    func decode(_ ids: [Int32]) -> String {
        ids.compactMap { id -> String? in
            let idx = Int(id)
            guard idx > 0, idx < idToChar.count else { return nil }
            return idToChar[idx]
        }.joined()
    }

    /// Generate Intel 8080 Altair BASIC assembly text starting from `prompt`.
    func generate(prompt: String, maxNewChars: Int = 200, temperature: Float = 0.7) throws -> String {
        var tokens = encode(prompt)

        for _ in 0..<maxNewChars {
            let suffix = Array(tokens.suffix(contextLength))
            let padCount = max(0, contextLength - suffix.count)
            let window = Array(repeating: padId, count: padCount) + suffix

            let inputArray = try MLMultiArray(
                shape: [1, NSNumber(value: contextLength)],
                dataType: .float32
            )
            for (i, tok) in window.enumerated() {
                inputArray[i] = NSNumber(value: Float(tok))
            }

            let provider = try MLDictionaryFeatureProvider(dictionary: ["input_ids": inputArray])
            let output = try model.prediction(from: provider)

            guard let logitsArray = output.featureValue(for: "next_token_logits")?.multiArrayValue else {
                break
            }

            let vocabSize = logitsArray.count
            var scaled = [Float](repeating: 0, count: vocabSize)
            var maxLogit: Float = -.greatestFiniteMagnitude
            let invTemp = 1.0 / max(temperature, 1e-4)

            for i in 0..<vocabSize {
                let v: Float = (i == Int(padId)) ? -1e9 : logitsArray[i].floatValue * invTemp
                scaled[i] = v
                if v > maxLogit { maxLogit = v }
            }

            var probs = [Float](repeating: 0, count: vocabSize)
            var sumExp: Float = 0
            for i in 0..<vocabSize {
                let e = exp(scaled[i] - maxLogit)
                probs[i] = e
                sumExp += e
            }

            let r = Float.random(in: 0..<sumExp)
            var cumulative: Float = 0
            var nextId: Int32 = 1
            for i in 0..<vocabSize {
                cumulative += probs[i]
                if cumulative >= r {
                    nextId = Int32(i)
                    break
                }
            }

            tokens.append(nextId)
        }

        return decode(tokens)
    }
}
