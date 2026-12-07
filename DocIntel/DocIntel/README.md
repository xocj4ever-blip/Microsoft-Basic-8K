# DocIntel

Apple Vision OCR + a MobileViT model trained in TensorFlow, exported as a Core ML `.mlmodel`.

```
image / PDF ──► PDFKit / ImageIO ──► Apple Vision ──┬─► OCR text + boxes ─► DataExtractor ─► JSON (emails, dates, amounts, key/values, barcodes)
                                                    └─► FeatureEncoder ─► ocr_features (1296 floats) ─┐
              page letterboxed to 256×256 ─────────────────────────────────────────────── image ───┤
                                                                                                    ▼
                                            MobileViT (TensorFlow) + OCR MLP fusion ─► coremltools ─► DocIntelClassifier.mlmodel
                                                                                                    ▼
                                                     Vision VNCoreMLRequest (image + featureProvider) ─► document class
```

## Requirements

- macOS 14+, Xcode 16+ (the project uses folder-synchronized groups)
- Python 3.10 or 3.11 for training (`brew install python@3.11`). The script creates `Training/.venv` and installs
  `tensorflow==2.15.1`, `coremltools 8.x`, `numpy<2`, `pillow`.

## Workflow

1. **Open** `DocIntel.xcodeproj`, select the **DocIntel** scheme, Run.
2. **Analyze tab**: open images or PDFs. Each page is OCR'd with `VNRecognizeTextRequest`; barcodes
   (`VNDetectBarcodesRequest`) and the paper region (`VNDetectDocumentSegmentationRequest`) are detected, and
   structured data is extracted. Results are shown as JSON.
3. **Build Dataset tab**: choose an input folder with one sub-folder per class, e.g.

   ```
   Documents/invoice/*.pdf   Documents/receipt/*.jpg   Documents/letter/*.png ...
   ```

   and an output folder (default the trainer expects is `<project>/Dataset`). This writes `images/`, `manifest.jsonl`,
   `labels.json`, `feature_spec.json`.
4. **Train + export**: select the **TrainModel** scheme and Build (⌘B), or from Terminal:

   ```sh
   Training/train_and_export.sh /path/to/Dataset
   ```

   Env overrides: `DOCINTEL_DATASET`, `DOCINTEL_VARIANT` (`xxs` | `xs` | `s`), `DOCINTEL_EPOCHS`, `PYTHON`.
   Output: `Models/DocIntelClassifier.mlmodel` (and the TF run in `Models/run-<variant>/`). On macOS the export
   step also runs a Keras vs Core ML parity check.
5. **Use the model**: Analyze tab → *Load .mlmodel…*, or drag `DocIntelClassifier.mlmodel` into the `DocIntel`
   folder in Xcode to bundle it (the app loads a bundled `DocIntelClassifier` automatically).

## Layout

| Path | What |
|---|---|
| `DocIntel/Vision/DocumentLoader.swift` | Images (ImageIO, EXIF-upright, multi-page TIFF) and PDFs (PDFKit at 200 DPI) → `CGImage` pages |
| `DocIntel/Vision/OCREngine.swift` | Apple Vision OCR, barcodes, document segmentation; reading-order sort |
| `DocIntel/Vision/DataExtractor.swift` | Emails, phones, URLs, addresses, dates, money, totals, key/value pairs (inline and layout-based) |
| `DocIntel/Features/FeatureEncoder.swift` | `FeatureSpec` + the OCR feature vector + the 256×256 letterbox. **Single source of truth** for model inputs |
| `DocIntel/Pipeline/DatasetBuilder.swift` | Writes the training set |
| `DocIntel/Pipeline/ModelRunner.swift` | Runs the `.mlmodel` through `VNCoreMLRequest` |
| `Training/mobilevit.py` | MobileViT XXS/XS/S in tf.keras + fusion head |
| `Training/train.py` | AdamW, cosine schedule with warmup, label smoothing, class weights, split by source document |
| `Training/export_coreml.py` | coremltools → `.mlmodel` (neural network backend), classifier labels, metadata |

## Model

- Inputs: `image` (256×256 RGB, Core ML scales by 1/255) and `ocr_features` (1×1296 float32:
  1024 signed-hashed word/bigram buckets, a 16×16 text-coverage grid, 16 layout/data statistics).
- Outputs: `classLabel`, `classLabelProbs`.
- MobileViT is trained from scratch (no pretrained TensorFlow MobileViT weights are used), so plan on a few hundred
  pages per class. `xxs` is the default; try `xs`/`s` with more data.

## Notes

- `.mlmodel` (as opposed to `.mlpackage`) only exists for the Core ML *neural network* format, so the export uses
  `convert_to="neuralnetwork"` with a macOS 11 deployment target. The MobileViT graph is written with static shapes
  and tensors no higher than rank 5 so it fits that format.
- If you change `FeatureEncoder`, bump `FeatureSpec.version` and `SUPPORTED_ENCODER_VERSION` in
  `Training/dataset.py`, rebuild the dataset and retrain.
- The app target has App Sandbox off so it can read and write the folders you choose for datasets.
