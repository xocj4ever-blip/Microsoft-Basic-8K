import Foundation
import SwiftUI

struct AnalyzedPage: Identifiable {
    let id = UUID()
    let analysis: PageAnalysis
    let prediction: Prediction?
    let predictionError: String?
}

@MainActor
final class AppModel: ObservableObject {
    // Analyze
    @Published var pages: [AnalyzedPage] = []
    @Published var selectedPageID: AnalyzedPage.ID?
    @Published var isAnalyzing = false

    // Dataset
    @Published var datasetInput: URL?
    @Published var datasetOutput: URL?
    @Published var datasetProgress: Double = 0
    @Published var datasetLog: [String] = []
    @Published var isBuildingDataset = false

    // Model
    @Published var modelName: String?
    @Published var errorMessage: String?

    private var runner: ModelRunner?

    init() {
        if let bundled = ModelRunner.bundled() {
            runner = bundled
            modelName = "DocIntelClassifier (bundled)"
        }
    }

    var selectedPage: AnalyzedPage? { pages.first { $0.id == selectedPageID } ?? pages.first }

    func loadModel(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            runner = try ModelRunner(modelURL: url)
            modelName = url.lastPathComponent
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func analyze(_ urls: [URL]) {
        isAnalyzing = true
        let runner = self.runner
        Task.detached(priority: .userInitiated) {
            let analyzer = DocumentAnalyzer()
            var results: [AnalyzedPage] = []
            var errors: [String] = []
            for url in urls {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do {
                    for page in try analyzer.analyze(url) {
                        var prediction: Prediction?
                        var predictionError: String?
                        if let runner {
                            do { prediction = try runner.predict(page) } catch { predictionError = error.localizedDescription }
                        }
                        results.append(AnalyzedPage(analysis: page, prediction: prediction, predictionError: predictionError))
                    }
                } catch {
                    errors.append("\(url.lastPathComponent): \(error.localizedDescription)")
                }
            }
            await MainActor.run {
                self.pages = results
                self.selectedPageID = results.first?.id
                self.isAnalyzing = false
                if !errors.isEmpty { self.errorMessage = errors.joined(separator: "\n") }
            }
        }
    }

    func buildDataset() {
        guard let input = datasetInput, let output = datasetOutput else { return }
        isBuildingDataset = true
        datasetProgress = 0
        datasetLog = ["Building dataset from \(input.path)"]
        Task.detached(priority: .userInitiated) {
            let inScoped = input.startAccessingSecurityScopedResource()
            let outScoped = output.startAccessingSecurityScopedResource()
            defer {
                if inScoped { input.stopAccessingSecurityScopedResource() }
                if outScoped { output.stopAccessingSecurityScopedResource() }
            }
            do {
                let summary = try DatasetBuilder().build(inputRoot: input, outputRoot: output) { done, total, message in
                    Task { @MainActor in
                        self.datasetProgress = total == 0 ? 1 : Double(done) / Double(total)
                        self.datasetLog.append("[\(done)/\(total)] \(message)")
                    }
                }
                await MainActor.run {
                    self.datasetLog.append("Wrote \(summary.pages) pages from \(summary.documents) documents.")
                    for (label, count) in summary.perClass.sorted(by: { $0.key < $1.key }) {
                        self.datasetLog.append("  \(label): \(count) pages")
                    }
                    for failure in summary.failures { self.datasetLog.append("  FAILED \(failure)") }
                    self.datasetLog.append("Next: run the TrainModel scheme, or Training/train_and_export.sh \(output.path)")
                    self.isBuildingDataset = false
                }
            } catch {
                await MainActor.run {
                    self.errorMessage = error.localizedDescription
                    self.isBuildingDataset = false
                }
            }
        }
    }

    func exportJSON(for page: AnalyzedPage) -> String {
        struct Export: Encodable {
            let source: String
            let page: Int
            let predictedClass: String?
            let confidence: Float?
            let text: String
            let extracted: ExtractedData
        }
        let export = Export(source: page.analysis.source.lastPathComponent, page: page.analysis.pageIndex,
                            predictedClass: page.prediction?.label, confidence: page.prediction?.confidence,
                            text: page.analysis.ocr.fullText, extracted: page.analysis.extracted)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(export)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }
}
