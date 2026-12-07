import CoreML
import Foundation

/// Errors thrown while loading or running `Basic8KLanguageModel.mlmodel`.
enum Basic8KGeneratorError: LocalizedError, Sendable {
    case modelNotFound(String)
    case missingVocabularyMetadata
    case invalidInputTensor
    case missingOutputLogits

    var errorDescription: String? {
        switch self {
        case .modelNotFound(let name):
            return "Could not find \(name).mlmodelc or \(name).mlmodel in the app bundle."
        case .missingVocabularyMetadata:
            return "Missing embedded vocab_json in Basic8KLanguageModel.mlmodel metadata."
        case .invalidInputTensor:
            return "Failed to allocate the Core ML input_ids tensor."
        case .missingOutputLogits:
            return "Model prediction did not return next_token_logits."
        }
    }
}

/// Metadata embedded inside `Basic8KLanguageModel.mlmodel`.
struct Basic8KModelMetadata: Sendable, Equatable {
    let shortDescription: String
    let author: String
    let version: String
    let architecture: String
    let paramCount: Int?
    let contextLength: Int
    let vocabSize: Int
    let corpusFiles: [String]
    let corpusChars: Int?
    let bestValLoss: Double?
    let bestValPerplexity: Double?
}

/// Candidate next character and its probability at a decoding step.
struct TokenCandidate: Identifiable, Sendable, Equatable {
    let id: Int32
    let token: String
    let probability: Float

    var displayLabel: String {
        switch token {
        case "\n": return "↵"
        case " ": return "␣"
        case "\t": return "⇥"
        default: return token
        }
    }
}

/// Sampling configuration for Intel 8080 Altair BASIC assembly generation.
struct GenerationOptions: Sendable, Equatable {
    var maxNewChars: Int = 240
    var temperature: Float = 0.7
    var topK: Int = 0
    var seed: UInt64? = nil
}

/// A single streamed character emitted during generation.
struct GenerationStep: Sendable {
    let character: String
    let stepIndex: Int
    let totalSteps: Int
    let topCandidates: [TokenCandidate]
}

/// Deterministic 64-bit SplitMix PRNG for reproducible seeded generations.
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

/// Core ML runner for `Basic8KLanguageModel.mlmodel` on macOS and iOS.
///
/// Supports both Xcode-compiled `.mlmodelc` bundles and raw `.mlmodel` files,
/// reads the embedded character vocabulary from Core ML metadata, and provides
/// both synchronous and streaming async generation.
struct Basic8KGenerator: @unchecked Sendable {
    let model: MLModel
    let idToChar: [String]
    let charToId: [String: Int32]
    let contextLength: Int
    let padId: Int32
    let inputDataType: MLMultiArrayDataType
    let metadata: Basic8KModelMetadata

    /// Load `Basic8KLanguageModel` directly from an app bundle (prefers precompiled `.mlmodelc`).
    init(
        bundle: Bundle = .main,
        modelName: String = "Basic8KLanguageModel",
        computeUnits: MLComputeUnits = .all
    ) throws {
        let config = MLModelConfiguration()
        config.computeUnits = computeUnits

        if let compiledURL = bundle.url(forResource: modelName, withExtension: "mlmodelc") {
            try self.init(modelURL: compiledURL, configuration: config)
        } else if let rawURL = bundle.url(forResource: modelName, withExtension: "mlmodel") {
            try self.init(modelURL: rawURL, configuration: config)
        } else {
            throw Basic8KGeneratorError.modelNotFound(modelName)
        }
    }

    /// Load from either a compiled `.mlmodelc` directory or an uncompiled `.mlmodel` file.
    init(modelURL: URL, configuration: MLModelConfiguration = MLModelConfiguration()) throws {
        let resolvedURL: URL
        if modelURL.pathExtension.lowercased() == "mlmodelc" {
            resolvedURL = modelURL
        } else {
            resolvedURL = try MLModel.compileModel(at: modelURL)
        }

        let loadedModel = try MLModel(contentsOf: resolvedURL, configuration: configuration)
        self.model = loadedModel

        let modelMetadata = loadedModel.modelDescription.metadata
        guard
            let userMeta = modelMetadata[.creatorDefinedKey] as? [String: String],
            let vocabJSON = userMeta["vocab_json"],
            let vocabData = vocabJSON.data(using: .utf8),
            let parsed = try JSONSerialization.jsonObject(with: vocabData) as? [String: Any],
            let idToChar = parsed["id_to_char"] as? [String]
        else {
            throw Basic8KGeneratorError.missingVocabularyMetadata
        }

        self.idToChar = idToChar
        var lookup: [String: Int32] = [:]
        lookup.reserveCapacity(idToChar.count)
        for (idx, ch) in idToChar.enumerated() {
            lookup[ch] = Int32(idx)
        }
        self.charToId = lookup
        self.padId = Int32((parsed["pad_id"] as? Int) ?? 0)
        self.contextLength = Int(userMeta["context_length"] ?? "64") ?? 64
        self.inputDataType = loadedModel.modelDescription
            .inputDescriptionsByName["input_ids"]?
            .multiArrayConstraint?
            .dataType ?? .float32

        let corpusFiles = (userMeta["corpus_files"] ?? "")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        self.metadata = Basic8KModelMetadata(
            shortDescription: (modelMetadata[MLModelMetadataKey.description] as? String) ??
                "Character-level 2-layer LSTM trained on 1975 Microsoft Altair 8K BASIC (Intel 8080 assembly).",
            author: (modelMetadata[MLModelMetadataKey.author] as? String) ?? "Microsoft Altair 8K BASIC (1975)",
            version: (modelMetadata[MLModelMetadataKey.versionString] as? String) ?? "1.0.0",
            architecture: userMeta["architecture"] ?? "Embedding -> 2-layer LSTM -> Linear -> Softmax",
            paramCount: userMeta["param_count"].flatMap(Int.init),
            contextLength: self.contextLength,
            vocabSize: Int(userMeta["vocab_size"] ?? "") ?? idToChar.count,
            corpusFiles: corpusFiles,
            corpusChars: userMeta["corpus_chars"].flatMap(Int.init),
            bestValLoss: userMeta["best_val_loss"].flatMap(Double.init),
            bestValPerplexity: userMeta["best_val_perplexity"].flatMap(Double.init)
        )
    }

    /// Encode text into character token IDs (normalizing Windows CRLF line endings).
    func encode(_ text: String) -> [Int32] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\t", with: "        ")
        return normalized.compactMap { charToId[String($0)] }
    }

    /// Decode token IDs back into assembly text, omitting padding tokens.
    func decode(_ ids: [Int32]) -> String {
        ids.compactMap { id -> String? in
            let idx = Int(id)
            guard idx != Int(padId), idx >= 0, idx < idToChar.count else { return nil }
            return idToChar[idx]
        }.joined()
    }

    /// Return unique characters in `text` that are not present in the model vocabulary.
    func unsupportedCharacters(in text: String) -> [Character] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\t", with: "        ")
        var seen: Set<Character> = []
        var missing: [Character] = []
        for ch in normalized {
            if charToId[String(ch)] == nil, seen.insert(ch).inserted {
                missing.append(ch)
            }
        }
        return missing
    }

    /// Synchronously generate Intel 8080 Altair BASIC assembly text starting from `prompt`.
    func generate(
        prompt: String,
        maxNewChars: Int = 200,
        temperature: Float = 0.7,
        topK: Int = 0,
        seed: UInt64? = nil
    ) throws -> String {
        var tokens = encode(prompt)
        let inputArray = try makeInputArray()

        var seededRNG = seed.map { SplitMix64(seed: $0) }
        var systemRNG = SystemRandomNumberGenerator()

        for _ in 0..<max(0, maxNewChars) {
            let (nextId, _) = try predictNextToken(
                tokens: tokens,
                inputArray: inputArray,
                temperature: temperature,
                topK: topK,
                sample: { total in
                    if seededRNG != nil {
                        return Float.random(in: 0..<total, using: &seededRNG!)
                    } else {
                        return Float.random(in: 0..<total, using: &systemRNG)
                    }
                }
            )
            tokens.append(nextId)
        }

        return decode(tokens)
    }

    /// Stream generated characters asynchronously off the main thread with cancellation support.
    func streamGenerate(
        prompt: String,
        options: GenerationOptions
    ) -> AsyncThrowingStream<GenerationStep, Error> {
        let generator = self
        return AsyncThrowingStream { continuation in
            let worker = Task.detached(priority: .userInitiated) {
                do {
                    var tokens = generator.encode(prompt)
                    let inputArray = try generator.makeInputArray()
                    let totalSteps = max(0, options.maxNewChars)

                    var seededRNG = options.seed.map { SplitMix64(seed: $0) }
                    var systemRNG = SystemRandomNumberGenerator()

                    for step in 0..<totalSteps {
                        if Task.isCancelled {
                            break
                        }

                        let (nextId, topCandidates) = try generator.predictNextToken(
                            tokens: tokens,
                            inputArray: inputArray,
                            temperature: options.temperature,
                            topK: options.topK,
                            sample: { total in
                                if seededRNG != nil {
                                    return Float.random(in: 0..<total, using: &seededRNG!)
                                } else {
                                    return Float.random(in: 0..<total, using: &systemRNG)
                                }
                            }
                        )

                        tokens.append(nextId)
                        let emitted = generator.decode([nextId])
                        continuation.yield(
                            GenerationStep(
                                character: emitted,
                                stepIndex: step + 1,
                                totalSteps: totalSteps,
                                topCandidates: topCandidates
                            )
                        )
                    }

                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                worker.cancel()
            }
        }
    }

    // MARK: - Private Core ML Inference Helpers

    private func makeInputArray() throws -> MLMultiArray {
        do {
            return try MLMultiArray(
                shape: [1, NSNumber(value: contextLength)],
                dataType: inputDataType
            )
        } catch {
            throw Basic8KGeneratorError.invalidInputTensor
        }
    }

    private func fillInputArray(_ inputArray: MLMultiArray, from tokens: [Int32]) {
        let suffixCount = min(tokens.count, contextLength)
        let padCount = contextLength - suffixCount
        let startIdx = tokens.count - suffixCount

        switch inputDataType {
        case .float32:
            let ptr = inputArray.dataPointer.assumingMemoryBound(to: Float.self)
            for i in 0..<padCount {
                ptr[i] = Float(padId)
            }
            for i in 0..<suffixCount {
                ptr[padCount + i] = Float(tokens[startIdx + i])
            }
        case .int32:
            let ptr = inputArray.dataPointer.assumingMemoryBound(to: Int32.self)
            for i in 0..<padCount {
                ptr[i] = padId
            }
            for i in 0..<suffixCount {
                ptr[padCount + i] = tokens[startIdx + i]
            }
        case .double:
            let ptr = inputArray.dataPointer.assumingMemoryBound(to: Double.self)
            for i in 0..<padCount {
                ptr[i] = Double(padId)
            }
            for i in 0..<suffixCount {
                ptr[padCount + i] = Double(tokens[startIdx + i])
            }
        default:
            for i in 0..<padCount {
                inputArray[i] = NSNumber(value: Float(padId))
            }
            for i in 0..<suffixCount {
                inputArray[padCount + i] = NSNumber(value: Float(tokens[startIdx + i]))
            }
        }
    }

    private func predictNextToken(
        tokens: [Int32],
        inputArray: MLMultiArray,
        temperature: Float,
        topK: Int,
        sample: (Float) -> Float
    ) throws -> (Int32, [TokenCandidate]) {
        fillInputArray(inputArray, from: tokens)

        let provider = try MLDictionaryFeatureProvider(dictionary: ["input_ids": inputArray])
        let output = try model.prediction(from: provider)

        guard let logitsArray = output.featureValue(for: "next_token_logits")?.multiArrayValue else {
            throw Basic8KGeneratorError.missingOutputLogits
        }

        let vocabSize = logitsArray.count
        let padIndex = Int(padId)
        let effectiveTemp = max(temperature, 1e-4)
        let invTemp: Float = 1.0 / effectiveTemp

        var scaled = [Float](repeating: -1e9, count: vocabSize)
        var maxLogit: Float = -.greatestFiniteMagnitude
        var bestIdx = (padIndex == 0 ? 1 : 0)

        for i in 0..<vocabSize {
            if i == padIndex { continue }
            let val = logitsArray[i].floatValue * invTemp
            scaled[i] = val
            if val > maxLogit {
                maxLogit = val
                bestIdx = i
            }
        }

        // Apply optional top-k truncation before softmax.
        var activeIndices: [Int]
        if topK > 0 && topK < vocabSize - 1 {
            activeIndices = (0..<vocabSize)
                .filter { $0 != padIndex }
                .sorted { scaled[$0] > scaled[$1] }
                .prefix(topK)
                .map { $0 }
        } else {
            activeIndices = (0..<vocabSize).filter { $0 != padIndex }
        }

        var weights = [Float](repeating: 0, count: activeIndices.count)
        var sumExp: Float = 0
        for (pos, idx) in activeIndices.enumerated() {
            let e = exp(scaled[idx] - maxLogit)
            weights[pos] = e
            sumExp += e
        }

        // Build top-5 candidates for live probability visualization.
        let ranked = zip(activeIndices, weights)
            .sorted { $0.1 > $1.1 }
            .prefix(5)
            .map { idx, weight -> TokenCandidate in
                let prob = sumExp > 0 ? (weight / sumExp) : 0
                let label = (idx < idToChar.count) ? idToChar[idx] : "?"
                return TokenCandidate(id: Int32(idx), token: label, probability: prob)
            }

        // Greedy decoding when temperature is near zero.
        if temperature <= 0.01 || sumExp <= 0 {
            return (Int32(bestIdx), ranked)
        }

        let r = sample(sumExp)
        var cumulative: Float = 0
        var chosenId = Int32(bestIdx)
        for (pos, idx) in activeIndices.enumerated() {
            cumulative += weights[pos]
            if cumulative >= r {
                chosenId = Int32(idx)
                break
            }
        }

        return (chosenId, ranked)
    }
}
