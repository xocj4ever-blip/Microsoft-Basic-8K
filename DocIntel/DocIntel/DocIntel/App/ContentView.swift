import SwiftUI
import UniformTypeIdentifiers

private enum ImportTarget {
    case documents, datasetInput, datasetOutput, model

    var types: [UTType] {
        switch self {
        case .documents: return [.pdf, .image]
        case .datasetInput, .datasetOutput: return [.folder]
        case .model: return [UTType(filenameExtension: "mlmodel") ?? .data, UTType(filenameExtension: "mlmodelc") ?? .data]
        }
    }
    var multiple: Bool { self == .documents }
}

struct ContentView: View {
    @StateObject private var model = AppModel()
    @State private var importTarget: ImportTarget = .documents
    @State private var showImporter = false

    var body: some View {
        TabView {
            analyzeTab.tabItem { Label("Analyze", systemImage: "doc.text.viewfinder") }
            datasetTab.tabItem { Label("Build Dataset", systemImage: "square.stack.3d.up") }
        }
        .padding()
        .frame(minWidth: 1000, minHeight: 680)
        .fileImporter(isPresented: $showImporter, allowedContentTypes: importTarget.types,
                      allowsMultipleSelection: importTarget.multiple) { result in
            guard case .success(let urls) = result, let first = urls.first else { return }
            switch importTarget {
            case .documents: model.analyze(urls)
            case .datasetInput: model.datasetInput = first
            case .datasetOutput: model.datasetOutput = first
            case .model: model.loadModel(first)
            }
        }
        .alert("Error", isPresented: Binding(get: { model.errorMessage != nil },
                                             set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private func pick(_ target: ImportTarget) {
        importTarget = target
        showImporter = true
    }

    // MARK: Analyze

    private var analyzeTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button("Open Images / PDFs…") { pick(.documents) }
                    .disabled(model.isAnalyzing)
                Button("Load .mlmodel…") { pick(.model) }
                Text(model.modelName.map { "Model: \($0)" } ?? "No model loaded — OCR + data extraction only")
                    .foregroundStyle(.secondary)
                Spacer()
                if model.isAnalyzing { ProgressView().controlSize(.small) }
            }
            HSplitView {
                List(model.pages, selection: $model.selectedPageID) { page in
                    VStack(alignment: .leading) {
                        Text(page.analysis.source.lastPathComponent).lineLimit(1)
                        Text("Page \(page.analysis.pageIndex + 1)" + (page.prediction.map { " · \($0.label)" } ?? ""))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(minWidth: 220, maxWidth: 300)

                if let page = model.selectedPage {
                    PageDetailView(page: page, json: model.exportJSON(for: page))
                } else {
                    Text("Open an image or PDF to run Apple Vision OCR.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    // MARK: Dataset

    private var datasetTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Each sub-folder of the input folder is one class (e.g. invoice/, receipt/, letter/). Every image and PDF page is run through Vision OCR, encoded, and written as MobileViT training data.")
                .foregroundStyle(.secondary)
            HStack {
                Button("Input folder…") { pick(.datasetInput) }
                Text(model.datasetInput?.path ?? "not set").foregroundStyle(.secondary).lineLimit(1)
            }
            HStack {
                Button("Output folder…") { pick(.datasetOutput) }
                Text(model.datasetOutput?.path ?? "not set").foregroundStyle(.secondary).lineLimit(1)
            }
            HStack {
                Button("Build Dataset") { model.buildDataset() }
                    .disabled(model.datasetInput == nil || model.datasetOutput == nil || model.isBuildingDataset)
                ProgressView(value: model.datasetProgress).frame(maxWidth: 300)
            }
            ScrollView {
                Text(model.datasetLog.joined(separator: "\n"))
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(nsColor: .textBackgroundColor))
        }
    }
}

private struct PageDetailView: View {
    let page: AnalyzedPage
    let json: String

    var body: some View {
        HSplitView {
            VStack {
                Image(decorative: page.analysis.pageImage, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .overlay { BoxesOverlay(lines: page.analysis.ocr.lines) }
                if let p = page.prediction {
                    VStack(alignment: .leading) {
                        Text("\(p.label)  \(Int(p.confidence * 100))%").font(.headline)
                        ForEach(Array(p.ranked.prefix(5).enumerated()), id: \.offset) { _, r in
                            HStack {
                                Text(r.label).frame(width: 120, alignment: .leading)
                                ProgressView(value: Double(r.confidence))
                            }
                        }
                    }
                } else if let err = page.predictionError {
                    Text(err).foregroundStyle(.red)
                }
            }
            .frame(minWidth: 300)

            ScrollView {
                Text(json)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minWidth: 300)
        }
    }
}

/// Draws Vision's text boxes on top of the page.
private struct BoxesOverlay: View {
    let lines: [OCRLine]
    var body: some View {
        GeometryReader { geo in
            Path { path in
                for l in lines {
                    path.addRect(CGRect(x: l.box.x * geo.size.width, y: l.box.y * geo.size.height,
                                        width: l.box.width * geo.size.width, height: l.box.height * geo.size.height))
                }
            }
            .stroke(Color.accentColor.opacity(0.8), lineWidth: 1)
        }
    }
}
