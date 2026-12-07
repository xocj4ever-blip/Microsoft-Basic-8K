import SwiftUI

/// Sheet displaying metadata and character vocabulary embedded in `Basic8KLanguageModel.mlmodel`.
struct ModelInfoView: View {
    let metadata: Basic8KModelMetadata
    let vocabulary: [String]
    @Environment(\.dismiss) private var dismiss

    private let vocabColumns = [
        GridItem(.adaptive(minimum: 42, maximum: 54), spacing: 6)
    ]

    var body: some View {
        NavigationStack {
            List {
                Section("Overview") {
                    Text(metadata.shortDescription)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    LabeledContent("Version", value: metadata.version)
                    LabeledContent("Author", value: metadata.author)
                    LabeledContent("Architecture", value: metadata.architecture)
                }

                Section("Model Specs") {
                    if let params = metadata.paramCount {
                        LabeledContent("Parameters", value: params.formatted())
                    }
                    LabeledContent("Context Window", value: "\(metadata.contextLength) chars")
                    LabeledContent("Vocabulary Size", value: "\(metadata.vocabSize) tokens")
                    if let corpusChars = metadata.corpusChars {
                        LabeledContent("Training Corpus", value: "\(corpusChars.formatted()) chars")
                    }
                    if let loss = metadata.bestValLoss {
                        LabeledContent("Best Val Loss", value: String(format: "%.4f", loss))
                    }
                    if let ppl = metadata.bestValPerplexity {
                        LabeledContent("Best Perplexity", value: String(format: "%.3f", ppl))
                    }
                }

                if !metadata.corpusFiles.isEmpty {
                    Section("Training Source Files") {
                        ForEach(metadata.corpusFiles, id: \.self) { file in
                            Label(file, systemImage: "doc.plaintext")
                                .font(.system(.callout, design: .monospaced))
                        }
                    }
                }

                Section("Embedded Vocabulary (\(vocabulary.count) Tokens)") {
                    LazyVGrid(columns: vocabColumns, spacing: 6) {
                        ForEach(Array(vocabulary.enumerated()), id: \.offset) { idx, token in
                            VStack(spacing: 2) {
                                Text(displaySymbol(for: token))
                                    .font(.system(.callout, design: .monospaced))
                                    .fontWeight(.semibold)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                                Text("\(idx)")
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .navigationTitle("Core ML Model Info")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 540)
        #endif
    }

    private func displaySymbol(for token: String) -> String {
        switch token {
        case "<PAD>": return "PAD"
        case "\n": return "↵"
        case " ": return "␣"
        default: return token
        }
    }
}
