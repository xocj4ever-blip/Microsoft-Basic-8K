import CoreGraphics
import CoreML
import Foundation
import Vision

struct Prediction {
    let label: String
    let confidence: Float
    let ranked: [(label: String, confidence: Float)]
}

enum ModelRunnerError: LocalizedError {
    case missingInput(String)
    case featureSizeMismatch(expected: Int, got: Int)
    case noResult

    var errorDescription: String? {
        switch self {
        case .missingInput(let n): return "The model has no input named '\(n)'. Was it exported by Training/export_coreml.py?"
        case .featureSizeMismatch(let e, let g): return "Model expects \(e) OCR features but the encoder produced \(g). Rebuild the dataset and retrain."
        case .noResult: return "The model returned no classification."
        }
    }
}

/// Runs the exported MobileViT .mlmodel through Apple Vision (VNCoreMLRequest).
/// The image goes in as Vision's image input; the OCR feature vector is supplied
/// through VNCoreMLModel.featureProvider for the model's second input.
final class ModelRunner {
    static let imageInput = "image"
    static let featureInput = "ocr_features"

    let mlModel: MLModel
    let featureCount: Int

    /// Accepts a .mlmodel (compiled on the fly) or an already compiled .mlmodelc.
    init(modelURL: URL) throws {
        let compiledURL = modelURL.pathExtension == "mlmodelc" ? modelURL : try MLModel.compileModel(at: modelURL)
        let config = MLModelConfiguration()
        config.computeUnits = .all
        mlModel = try MLModel(contentsOf: compiledURL, configuration: config)

        let inputs = mlModel.modelDescription.inputDescriptionsByName
        guard inputs[Self.imageInput]?.imageConstraint != nil else { throw ModelRunnerError.missingInput(Self.imageInput) }
        guard let shape = inputs[Self.featureInput]?.multiArrayConstraint?.shape else {
            throw ModelRunnerError.missingInput(Self.featureInput)
        }
        featureCount = shape.map(\.intValue).reduce(1, *)
    }

    /// Model bundled into the app target (drop DocIntelClassifier.mlmodel into the DocIntel folder).
    static func bundled() -> ModelRunner? {
        guard let url = Bundle.main.url(forResource: "DocIntelClassifier", withExtension: "mlmodelc") else { return nil }
        return try? ModelRunner(modelURL: url)
    }

    func predict(_ page: PageAnalysis) throws -> Prediction {
        guard page.features.count == featureCount else {
            throw ModelRunnerError.featureSizeMismatch(expected: featureCount, got: page.features.count)
        }
        let array = try MLMultiArray(shape: [1, NSNumber(value: featureCount)], dataType: .float32)
        let pointer = array.dataPointer.bindMemory(to: Float32.self, capacity: featureCount)
        for (i, v) in page.features.enumerated() { pointer[i] = v }
        let provider = try MLDictionaryFeatureProvider(dictionary: [Self.featureInput: MLFeatureValue(multiArray: array)])

        // A VNCoreMLModel's featureProvider is per-model state, so build one per call.
        let visionModel = try VNCoreMLModel(for: mlModel)
        visionModel.inputImageFeatureName = Self.imageInput
        visionModel.featureProvider = provider

        let request = VNCoreMLRequest(model: visionModel)
        // modelImage is already the exact 256x256 letterbox used in training.
        request.imageCropAndScaleOption = .scaleFill
        try VNImageRequestHandler(cgImage: page.modelImage, orientation: .up, options: [:]).perform([request])

        guard let results = request.results as? [VNClassificationObservation], let top = results.first else {
            throw ModelRunnerError.noResult
        }
        return Prediction(label: top.identifier, confidence: top.confidence,
                          ranked: results.map { (label: $0.identifier, confidence: $0.confidence) })
    }
}
