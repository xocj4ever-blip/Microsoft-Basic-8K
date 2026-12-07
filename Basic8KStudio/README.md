# Basic8K Studio (Xcode Multiplatform Project)

A native **macOS & iOS** SwiftUI Xcode project built around `Basic8KLanguageModel.mlmodel` — the character-level 2-layer LSTM Core ML language model trained on 1975 Microsoft Altair 8K BASIC (Intel 8080 assembly).

## Features

- **Core ML Integration (`Basic8KGenerator.swift`)**:
  - Automatically loads the Xcode-compiled `Basic8KLanguageModel.mlmodelc` from the app bundle (with automatic `MLModel.compileModel(at:)` fallback for raw `.mlmodel` URLs).
  - Reads the embedded 90-token character vocabulary (`vocab_json`) and model specs directly from `user_defined_metadata`.
  - Streams generated Intel 8080 assembly character-by-character off the main thread with instant cancellation (`⌘.`), live throughput (`ch/s`), and top-5 next-character probability bars.
  - Supports **Temperature** (including greedy decoding at `0.0`), **Max New Chars**, **Top-K filtering**, **Fixed Seed** (`SplitMix64` PRNG), and **Compute Units** (`Auto`, `CPU + GPU`, `CPU Only`).
- **Native Multiplatform SwiftUI UI**:
  - **macOS (13.0+)**: Split-view studio with sampling inspector, Altair 8K BASIC preset prompts, menu shortcuts (`⌘↩` Generate, `⌘.` Stop, `⌘K` Clear), clipboard copy, and `.asm` file export.
  - **iOS / iPadOS (16.0+)**: Adaptive `NavigationStack` interface with sampling controls sheet, Model Info & 90-character vocabulary viewer, and `.asm` export.

## Project Structure

```text
Basic8KStudio/
├── Basic8KStudio.xcodeproj/
│   ├── project.pbxproj
│   └── xcshareddata/xcschemes/Basic8KStudio.xcscheme
└── Basic8KStudio/
    ├── Basic8KStudioApp.swift        # @main SwiftUI App & macOS menu commands
    ├── Basic8KGenerator.swift        # Core ML inference engine & streaming API
    ├── GeneratorViewModel.swift      # ObservableObject state, presets, telemetry
    ├── ContentView.swift             # Multiplatform macOS & iOS UI
    ├── ModelInfoView.swift           # Embedded metadata & vocabulary inspector
    ├── Basic8KLanguageModel.mlmodel  # Core ML neural network (compiled by Xcode)
    ├── Basic8KStudio.entitlements    # macOS App Sandbox entitlements
    └── Assets.xcassets/              # AppIcon & AccentColor
```

## Opening in Xcode

1. Copy the `Basic8KStudio` folder to a Mac with **Xcode 14.3+** (recommended: Xcode 15 or 16).
2. Double-click `Basic8KStudio.xcodeproj`.
3. Select **My Mac** or any **iPhone / iPad Simulator** as the run destination.
4. Press **`⌘R`** to build and run.
   - If deploying to a physical iPhone/iPad, select your **Team** under **Signing & Capabilities**.
