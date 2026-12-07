import SwiftUI

@main
struct Basic8KStudioApp: App {
    @StateObject private var viewModel = GeneratorViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView(viewModel: viewModel)
        }
        #if os(macOS)
        .defaultSize(width: 1080, height: 740)
        .commands {
            CommandMenu("Generation") {
                Button("Generate Assembly") {
                    viewModel.startGeneration()
                }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!viewModel.isModelReady || viewModel.isGenerating)

                Button("Stop Generation") {
                    viewModel.stopGeneration()
                }
                .keyboardShortcut(".", modifiers: .command)
                .disabled(!viewModel.isGenerating)

                Divider()

                Button("Clear Output") {
                    viewModel.clearOutput()
                }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(viewModel.fullOutputText.isEmpty && !viewModel.isGenerating)
            }
        }
        #endif
    }
}
