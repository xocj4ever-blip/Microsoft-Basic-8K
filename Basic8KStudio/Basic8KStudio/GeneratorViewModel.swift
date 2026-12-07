import CoreML
import Foundation
import SwiftUI
import UniformTypeIdentifiers

#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// Preset Intel 8080 Altair 8K BASIC assembly prompts derived from the training corpus.
struct AssemblyPreset: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let subtitle: String
    let prompt: String

    static let defaults: [AssemblyPreset] = [
        AssemblyPreset(
            title: "START / Boot",
            subtitle: "0000H entry vector",
            prompt: """
            START:  DI                      ; DISABLE INTERRUPTS
                    JMP     INIT            ;
            """
        ),
        AssemblyPreset(
            title: "RST 1 · SYNCHK",
            subtitle: "Syntax character check",
            prompt: """
                    ORG     0008H
                    MOV     A,M             ; GET THE CURRENT CHARACTER
                    XTHL                    ;
            """
        ),
        AssemblyPreset(
            title: "RST 2 · CHRGET",
            subtitle: "Fetch next BASIC byte",
            prompt: """
            ; RST 2 - CHRGET (0010H)
            CHRGET: INX     H               ; INCREMENT TEXT POINTER
                    MOV     A,M             ;
            """
        ),
        AssemblyPreset(
            title: "PRINT Routine",
            subtitle: "Interpreter output loop",
            prompt: """
            PRINT:  CALL    OUTDO           ; OUTPUT CHARACTER
                    INX     H
            """
        ),
        AssemblyPreset(
            title: "Math Package",
            subtitle: "Floating-point FAC op",
            prompt: """
            FADD:   MOV     A,B             ; CHECK EXPONENT
                    ORA     A
                    RZ
            """
        ),
        AssemblyPreset(
            title: "Syntax Error",
            subtitle: "Error handler routine",
            prompt: """
            SNERR:  MVI     E,ERRSN         ; SYNTAX ERROR
                    JMP     ERROR
            """
        )
    ]
}

/// Selectable Core ML compute backend.
enum ComputePreference: String, CaseIterable, Identifiable, Sendable {
    case all = "Auto"
    case cpuAndGPU = "CPU + GPU"
    case cpuOnly = "CPU Only"

    var id: String { rawValue }

    var mlComputeUnits: MLComputeUnits {
        switch self {
        case .all: return .all
        case .cpuAndGPU: return .cpuAndGPU
        case .cpuOnly: return .cpuOnly
        }
    }
}

/// Exportable Intel 8080 assembly file document (`.asm`).
struct AssemblyDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }

    var text: String

    init(text: String = "") {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        if let data = configuration.file.regularFileContents,
           let content = String(data: data, encoding: .utf8) {
            self.text = content
        } else {
            self.text = ""
        }
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let data = text.data(using: .utf8) ?? Data()
        return FileWrapper(regularFileWithContents: data)
    }
}

/// Main view model driving `Basic8KGenerator` loading, streaming inference, and telemetry.
@MainActor
final class GeneratorViewModel: ObservableObject {
    // MARK: - Model State
    @Published private(set) var isModelLoading = false
    @Published private(set) var modelMetadata: Basic8KModelMetadata?
    @Published private(set) var vocabulary: [String] = []
    @Published var errorMessage: String?

    // MARK: - Prompt & Output
    @Published var prompt: String = AssemblyPreset.defaults[0].prompt
    @Published private(set) var committedPrompt: String = ""
    @Published private(set) var generatedContinuation: String = ""

    // MARK: - Sampling Parameters
    @Published var maxNewChars: Double = 240
    @Published var temperature: Double = 0.70
    @Published var topK: Int = 0
    @Published var useFixedSeed: Bool = false
    @Published var seedText: String = "1975"
    @Published var computePreference: ComputePreference = .all

    // MARK: - Live Generation Telemetry
    @Published private(set) var isGenerating = false
    @Published private(set) var generatedCharCount = 0
    @Published private(set) var targetCharCount = 0
    @Published private(set) var charsPerSecond: Double = 0
    @Published private(set) var elapsedSeconds: Double = 0
    @Published private(set) var topCandidates: [TokenCandidate] = []
    @Published var copiedToastVisible = false

    private var generator: Basic8KGenerator?
    private var generationTask: Task<Void, Never>?

    var isModelReady: Bool {
        generator != nil && !isModelLoading
    }

    var fullOutputText: String {
        if committedPrompt.isEmpty && generatedContinuation.isEmpty {
            return ""
        }
        return committedPrompt + generatedContinuation
    }

    var unsupportedPromptChars: [Character] {
        guard let generator else { return [] }
        return generator.unsupportedCharacters(in: prompt)
    }

    var encodedPromptLength: Int {
        generator?.encode(prompt).count ?? 0
    }

    var progressFraction: Double {
        guard targetCharCount > 0 else { return 0 }
        return min(1.0, Double(generatedCharCount) / Double(targetCharCount))
    }

    // MARK: - Model Loading

    func loadModelIfNeeded() {
        guard generator == nil, !isModelLoading else { return }
        reloadModel(using: computePreference)
    }

    func reloadModel(using preference: ComputePreference) {
        stopGeneration()
        computePreference = preference
        isModelLoading = true
        errorMessage = nil

        let units = preference.mlComputeUnits
        Task {
            do {
                let loaded = try await Task.detached(priority: .userInitiated) {
                    try Basic8KGenerator(computeUnits: units)
                }.value

                self.generator = loaded
                self.modelMetadata = loaded.metadata
                self.vocabulary = loaded.idToChar
                self.isModelLoading = false
            } catch {
                self.generator = nil
                self.isModelLoading = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Generation Control

    func startGeneration() {
        guard let generator else {
            errorMessage = "Model is not loaded yet."
            return
        }

        stopGeneration()
        errorMessage = nil

        let currentPrompt = prompt
        let parsedSeed: UInt64? = useFixedSeed ? UInt64(seedText.trimmingCharacters(in: .whitespacesAndNewlines)) : nil
        let options = GenerationOptions(
            maxNewChars: Int(maxNewChars),
            temperature: Float(temperature),
            topK: topK,
            seed: parsedSeed
        )

        committedPrompt = currentPrompt
        generatedContinuation = ""
        generatedCharCount = 0
        targetCharCount = options.maxNewChars
        charsPerSecond = 0
        elapsedSeconds = 0
        topCandidates = []
        isGenerating = true

        let startTime = Date()

        generationTask = Task { [weak self] in
            guard let self else { return }
            do {
                let stream = generator.streamGenerate(prompt: currentPrompt, options: options)
                for try await step in stream {
                    if Task.isCancelled { break }
                    self.generatedContinuation.append(step.character)
                    self.generatedCharCount = step.stepIndex
                    self.topCandidates = step.topCandidates

                    let elapsed = max(Date().timeIntervalSince(startTime), 0.001)
                    self.elapsedSeconds = elapsed
                    self.charsPerSecond = Double(step.stepIndex) / elapsed
                }
                self.isGenerating = false
            } catch is CancellationError {
                self.isGenerating = false
            } catch {
                self.isGenerating = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func stopGeneration() {
        generationTask?.cancel()
        generationTask = nil
        isGenerating = false
    }

    func clearOutput() {
        stopGeneration()
        committedPrompt = ""
        generatedContinuation = ""
        generatedCharCount = 0
        targetCharCount = 0
        charsPerSecond = 0
        elapsedSeconds = 0
        topCandidates = []
    }

    func continueFromOutput() {
        guard !fullOutputText.isEmpty else { return }
        prompt = fullOutputText
        startGeneration()
    }

    func applyPreset(_ preset: AssemblyPreset) {
        prompt = preset.prompt
    }

    func copyOutputToClipboard() {
        let text = fullOutputText.isEmpty ? prompt : fullOutputText
        guard !text.isEmpty else { return }

        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #elseif os(iOS)
        UIPasteboard.general.string = text
        #endif

        copiedToastVisible = true
        Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            self.copiedToastVisible = false
        }
    }
}
