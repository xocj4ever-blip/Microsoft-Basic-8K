"""Convert the trained TensorFlow model to a Core ML .mlmodel with coremltools.

    python export_coreml.py --run ../Models/run --out ../Models/DocIntelClassifier.mlmodel

A *.mlmodel* file (not .mlpackage) requires the Core ML "neuralnetwork"
backend, so the model is converted with convert_to="neuralnetwork".
"""
import argparse
import json
import os
import sys

import coremltools as ct
import numpy as np
import tensorflow as tf

from mobilevit import build_docintel_model


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--run", required=True, help="run folder written by train.py")
    ap.add_argument("--out", required=True, help="output .mlmodel path")
    ap.add_argument("--data", help="optional dataset folder, used for a Keras vs Core ML parity check on macOS")
    args = ap.parse_args()
    if not args.out.endswith(".mlmodel"):
        raise SystemExit("--out must end with .mlmodel")

    with open(os.path.join(args.run, "training_config.json")) as f:
        cfg = json.load(f)
    labels, size, n_feat = cfg["labels"], cfg["image_size"], cfg["feature_count"]

    # Rebuild the graph and load the trained weights (dropout is inactive at inference).
    model = build_docintel_model(len(labels), n_feat, size, cfg["variant"])
    model.load_weights(os.path.join(args.run, cfg["weights"]))
    model.trainable = False

    mlmodel = ct.convert(
        model,
        source="tensorflow",
        convert_to="neuralnetwork",
        inputs=[
            # Pixels arrive as 0-255 from Vision; the network was trained on 0-1.
            ct.ImageType(name="image", shape=(1, size, size, 3), scale=1.0 / 255.0,
                         color_layout=ct.colorlayout.RGB),
            ct.TensorType(name="ocr_features", shape=(1, n_feat), dtype=np.float32),
        ],
        classifier_config=ct.ClassifierConfig(labels),
        minimum_deployment_target=ct.target.macOS11,
    )

    # Stable output names for Swift: "classLabel" + "classLabelProbs".
    spec = mlmodel.get_spec()
    probs_name = spec.description.predictedProbabilitiesName
    if probs_name and probs_name != "classLabelProbs":
        ct.utils.rename_feature(spec, probs_name, "classLabelProbs")
    mlmodel = ct.models.MLModel(spec)

    mlmodel.author = "DocIntel"
    mlmodel.short_description = (f"MobileViT-{cfg['variant'].upper()} document classifier fused with "
                                 "Apple Vision OCR features. Trained in TensorFlow.")
    mlmodel.input_description["image"] = f"{size}x{size} RGB page, aspect-fit on white (FeatureEncoder.modelImage)"
    mlmodel.input_description["ocr_features"] = f"{n_feat} Apple Vision OCR features (FeatureEncoder.encode)"
    mlmodel.output_description["classLabel"] = "Predicted document class"
    mlmodel.output_description["classLabelProbs"] = "Probability per class"
    meta = mlmodel.user_defined_metadata
    meta["feature_spec"] = json.dumps(cfg["feature_spec"], sort_keys=True)
    meta["labels"] = json.dumps(labels)
    meta["val_accuracy"] = f"{cfg.get('val_accuracy', 0):.4f}"

    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    mlmodel.save(args.out)
    print(f"saved {args.out}")

    if args.data and sys.platform == "darwin":
        parity_check(model, mlmodel, args.data, labels, size)


def parity_check(keras_model, mlmodel, data_dir, labels, size, samples=8):
    """Compare Keras and Core ML outputs on a few dataset pages (macOS only)."""
    from PIL import Image

    with open(os.path.join(data_dir, "manifest.jsonl")) as f:
        records = [json.loads(l) for l, _ in zip(f, range(samples))]
    worst = 0.0
    for r in records:
        img = Image.open(os.path.join(data_dir, "images", r["image"])).convert("RGB").resize((size, size))
        feat = np.asarray(r["features"], dtype=np.float32)[None, :]
        k = keras_model.predict({"image": (np.asarray(img, np.float32) / 255.0)[None], "ocr_features": feat},
                                verbose=0)[0]
        c = mlmodel.predict({"image": img, "ocr_features": feat})["classLabelProbs"]
        c = np.asarray([c[l] for l in labels])
        worst = max(worst, float(np.abs(k - c).max()))
    print(f"parity check on {len(records)} pages: max |keras - coreml| = {worst:.5f}")
    if worst > 0.02:
        print("WARNING: Core ML output differs from Keras more than expected.")


if __name__ == "__main__":
    main()
