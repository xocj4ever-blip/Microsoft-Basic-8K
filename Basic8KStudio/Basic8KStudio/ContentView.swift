import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var viewModel: GeneratorViewModel
    @State private var showingModelInfo = false
    @State private var showingExporter = false
    @State private var showingControlsSheet = false

    private var surfaceBackground: Color {
        #if os(macOS)
        Color(nsColor: .textBackgroundColor)
        #else
        Color(uiColor: .secondarySystemBackground)
        #endif
    }

    var body: some View {
        Group {
            #if os(macOS)
            macOSLayout
            #else
            iOSLayout
            #endif
        }
        .onAppear {
            viewModel.loadModelIfNeeded()
        }
        .sheet(isPresented: $showingModelInfo) {
            if let metadata = viewModel.modelMetadata {
                ModelInfoView(metadata: metadata, vocabulary: viewModel.vocabulary)
            }
        }
        .fileExporter(
            isPresented: $showingExporter,
            document: AssemblyDocument(text: viewModel.fullOutputText),
            contentType: .plainText,
            defaultFilename: "altair_basic_generated.asm"
        ) { result in
            if case .failure(let error) = result {
                viewModel.errorMessage = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - macOS Split Studio Layout

    #if os(macOS)
    private var macOSLayout: some View {
        NavigationSplitView {
            controlsSidebar
                .navigationSplitViewColumnWidth(min: 270, ideal: 300, max: 360)
        } detail: {
            workspacePane
                .navigationTitle("Basic8K Studio")
                .navigationSubtitle("1975 Altair 8K BASIC · Intel 8080 Core ML Generator")
                .toolbar {
                    sharedToolbarItems
                }
        }
    }
    #endif

    // MARK: - iOS / iPadOS Adaptive Layout

    #if os(iOS)
    private var iOSLayout: some View {
        NavigationStack {
            workspacePane
                .navigationTitle("Basic8K Studio")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button {
                            showingControlsSheet = true
                        } label: {
                            Label("Controls", systemImage: "slider.horizontal.3")
                        }
                    }
                    sharedToolbarItems
                }
                .sheet(isPresented: $showingControlsSheet) {
                    NavigationStack {
                        controlsSidebar
                            .navigationTitle("Sampling & Presets")
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("Done") { showingControlsSheet = false }
                                }
                            }
                    }
                }
        }
    }
    #endif

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var sharedToolbarItems: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if viewModel.modelMetadata != nil {
                Button {
                    showingModelInfo = true
                } label: {
                    Label("Model Info", systemImage: "cpu")
                }
                .help("Inspect Core ML metadata and vocabulary")
            }

            Button {
                viewModel.copyOutputToClipboard()
            } label: {
                Label(
                    viewModel.copiedToastVisible ? "Copied" : "Copy",
                    systemImage: viewModel.copiedToastVisible ? "checkmark" : "doc.on.doc"
                )
            }
            .disabled(viewModel.fullOutputText.isEmpty && viewModel.prompt.isEmpty)

            Button {
                showingExporter = true
            } label: {
                Label("Export .asm", systemImage: "square.and.arrow.up")
            }
            .disabled(viewModel.fullOutputText.isEmpty)
        }
    }

    // MARK: - Sidebar Controls

    private var controlsSidebar: some View {
        Form {
            Section("Model Status") {
                HStack(spacing: 10) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 9, height: 9)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(statusTitle)
                            .font(.subheadline)
                            .fontWeight(.medium)
                        if let meta = viewModel.modelMetadata {
                            Text("Ctx \(meta.contextLength) · Vocab \(meta.vocabSize) · PPL \(String(format: "%.2f", meta.bestValPerplexity ?? 0))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if viewModel.isModelLoading {
                        ProgressView()
                            .controlSize(.small)
                    }
                }

                Picker("Compute", selection: computeBinding) {
                    ForEach(ComputePreference.allCases) { pref in
                        Text(pref.rawValue).tag(pref)
                    }
                }
                .disabled(viewModel.isGenerating)
            }

            Section("Sampling") {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Temperature")
                        Spacer()
                        Text(viewModel.temperature <= 0.01 ? "Greedy" : String(format: "%.2f", viewModel.temperature))
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $viewModel.temperature, in: 0.0...1.4, step: 0.05)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Max New Chars")
                        Spacer()
                        Text("\(Int(viewModel.maxNewChars))")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $viewModel.maxNewChars, in: 40...800, step: 20)
                }

                Picker("Top-K Filter", selection: $viewModel.topK) {
                    Text("Off (Full Vocab)").tag(0)
                    Text("Top 5").tag(5)
                    Text("Top 10").tag(10)
                    Text("Top 20").tag(20)
                    Text("Top 40").tag(40)
                }

                Toggle("Fixed Seed", isOn: $viewModel.useFixedSeed)
                if viewModel.useFixedSeed {
                    HStack {
                        Text("Seed")
                        Spacer()
                        TextField("1975", text: $viewModel.seedText)
                            .font(.system(.body, design: .monospaced))
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 110)
                            #if os(iOS)
                            .keyboardType(.numberPad)
                            #endif
                    }
                }
            }

            Section("Preset Prompts") {
                ForEach(AssemblyPreset.defaults) { preset in
                    Button {
                        viewModel.applyPreset(preset)
                        #if os(iOS)
                        showingControlsSheet = false
                        #endif
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(preset.title)
                                .font(.subheadline)
                                .fontWeight(.medium)
                                .foregroundStyle(.primary)
                            Text(preset.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            if !viewModel.topCandidates.isEmpty {
                Section("Next-Char Probabilities") {
                    ForEach(viewModel.topCandidates) { candidate in
                        HStack(spacing: 8) {
                            Text(candidate.displayLabel)
                                .font(.system(.caption, design: .monospaced))
                                .fontWeight(.semibold)
                                .frame(width: 24, alignment: .center)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))

                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(Color.secondary.opacity(0.15))
                                    Capsule()
                                        .fill(Color.accentColor)
                                        .frame(width: max(4, geo.size.width * CGFloat(candidate.probability)))
                                }
                            }
                            .frame(height: 8)

                            Text(String(format: "%4.1f%%", candidate.probability * 100))
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(width: 44, alignment: .trailing)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Main Workspace (Prompt + Live Output)

    private var workspacePane: some View {
        VStack(spacing: 14) {
            if let errorMessage = viewModel.errorMessage {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(errorMessage)
                        .font(.callout)
                    Spacer()
                    Button("Dismiss") {
                        viewModel.errorMessage = nil
                    }
                    .buttonStyle(.borderless)
                }
                .padding(10)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            }

            promptCard
            actionBar
            outputCard
        }
        .padding(16)
    }

    private var promptCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Intel 8080 Assembly Prompt", systemImage: "terminal")
                    .font(.headline)
                Spacer()
                let ctxLimit = viewModel.modelMetadata?.contextLength ?? 64
                Text("\(viewModel.encodedPromptLength) tokens (last \(ctxLimit) fed)")
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            TextEditor(text: $viewModel.prompt)
                .font(.system(.body, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(8)
                .frame(minHeight: 88, maxHeight: 130)
                .background(surfaceBackground, in: RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Color.secondary.opacity(0.22), lineWidth: 1)
                )

            if !viewModel.unsupportedPromptChars.isEmpty {
                let chars = viewModel.unsupportedPromptChars.map(String.init).joined(separator: " ")
                Label(
                    "Characters outside the 90-char model vocab will be skipped: \(chars)",
                    systemImage: "info.circle"
                )
                .font(.caption)
                .foregroundStyle(.orange)
            }
        }
    }

    private var actionBar: some View {
        HStack(spacing: 10) {
            if viewModel.isGenerating {
                Button(role: .destructive) {
                    viewModel.stopGeneration()
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .keyboardShortcut(".", modifiers: .command)
            } else {
                Button {
                    viewModel.startGeneration()
                } label: {
                    Label("Generate Assembly", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!viewModel.isModelReady)
                .keyboardShortcut(.return, modifiers: .command)
            }

            Button {
                viewModel.continueFromOutput()
            } label: {
                Label("Continue", systemImage: "forward.end.fill")
            }
            .buttonStyle(.bordered)
            .disabled(viewModel.isGenerating || viewModel.fullOutputText.isEmpty || !viewModel.isModelReady)

            Button {
                viewModel.clearOutput()
            } label: {
                Label("Clear", systemImage: "trash")
            }
            .buttonStyle(.bordered)
            .disabled(viewModel.fullOutputText.isEmpty && !viewModel.isGenerating)

            Spacer()

            if viewModel.generatedCharCount > 0 {
                HStack(spacing: 12) {
                    if viewModel.isGenerating {
                        ProgressView(value: viewModel.progressFraction)
                            .frame(width: 72)
                    }
                    Text("\(viewModel.generatedCharCount)/\(viewModel.targetCharCount) chars")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text(String(format: "%.1f ch/s", viewModel.charsPerSecond))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var outputCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Generated Output", systemImage: "chevron.left.forwardslash.chevron.right")
                    .font(.headline)
                Spacer()
                if !viewModel.generatedContinuation.isEmpty {
                    HStack(spacing: 12) {
                        HStack(spacing: 4) {
                            Circle().fill(Color.secondary).frame(width: 7, height: 7)
                            Text("Prompt")
                        }
                        HStack(spacing: 4) {
                            Circle().fill(Color.accentColor).frame(width: 7, height: 7)
                            Text("Generated")
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if viewModel.fullOutputText.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "cpu")
                                    .font(.system(size: 30))
                                    .foregroundStyle(.secondary)
                                Text("Ready to run Basic8KLanguageModel.mlmodel")
                                    .font(.headline)
                                    .foregroundStyle(.secondary)
                                Text("Choose a preset or enter Intel 8080 assembly above, then press Generate (⌘↩).")
                                    .font(.callout)
                                    .foregroundStyle(.tertiary)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity, minHeight: 220)
                            .padding()
                        } else {
                            let cursor = viewModel.isGenerating ? "▌" : ""
                            (
                                Text(viewModel.committedPrompt)
                                    .foregroundColor(.secondary)
                                + Text(viewModel.generatedContinuation)
                                    .foregroundColor(.primary)
                                + Text(cursor)
                                    .foregroundColor(.accentColor)
                            )
                            .font(.system(.body, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .padding(12)
                        }

                        Color.clear
                            .frame(height: 1)
                            .id("output-bottom")
                    }
                }
                .onChange(of: viewModel.generatedCharCount) { _ in
                    if viewModel.isGenerating {
                        proxy.scrollTo("output-bottom", anchor: .bottom)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(surfaceBackground, in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Color.secondary.opacity(0.22), lineWidth: 1)
            )
        }
    }

    // MARK: - Helpers

    private var computeBinding: Binding<ComputePreference> {
        Binding(
            get: { viewModel.computePreference },
            set: { newValue in
                guard newValue != viewModel.computePreference else { return }
                viewModel.reloadModel(using: newValue)
            }
        )
    }

    private var statusColor: Color {
        if viewModel.isModelLoading { return .orange }
        if viewModel.isModelReady { return .green }
        return .red
    }

    private var statusTitle: String {
        if viewModel.isModelLoading { return "Loading Core ML Model…" }
        if viewModel.isModelReady { return "Basic8KLanguageModel Ready" }
        return "Model Unavailable"
    }
}
