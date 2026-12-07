"""Train the DocIntel MobileViT + Apple Vision OCR fusion model with TensorFlow.

    python train.py --data ../Dataset --out ../Models/run --variant xxs --epochs 60
"""
import argparse
import json
import os

import tensorflow as tf

from dataset import class_weights, load_dataset_dir, make_tf_dataset, split_by_source
from mobilevit import build_docintel_model


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", required=True, help="dataset folder written by the DocIntel app")
    ap.add_argument("--out", required=True, help="output run folder")
    ap.add_argument("--variant", default="xxs", choices=["xxs", "xs", "s"])
    ap.add_argument("--epochs", type=int, default=60)
    ap.add_argument("--batch-size", type=int, default=16)
    ap.add_argument("--lr", type=float, default=2e-3)
    ap.add_argument("--weight-decay", type=float, default=0.01)
    ap.add_argument("--val-fraction", type=float, default=0.2)
    ap.add_argument("--seed", type=int, default=42)
    args = ap.parse_args()

    tf.keras.utils.set_random_seed(args.seed)
    os.makedirs(args.out, exist_ok=True)

    spec, labels, records = load_dataset_dir(args.data)
    train_records, val_records = split_by_source(records, args.val_fraction, args.seed)
    print(f"{len(labels)} classes, {len(train_records)} train pages, {len(val_records)} val pages")
    if not val_records:
        print("WARNING: no validation split (need >= 2 source documents per class); validating on train.")
        val_records = train_records

    image_size = spec["image_size"]
    train_ds = make_tf_dataset(train_records, labels, args.data, image_size, args.batch_size, training=True)
    val_ds = make_tf_dataset(val_records, labels, args.data, image_size, args.batch_size, training=False)

    model = build_docintel_model(len(labels), spec["feature_count"], image_size, args.variant)
    model.summary(line_length=120)

    steps = max(1, -(-len(train_records) // args.batch_size)) * args.epochs
    warmup = min(steps // 10, 500)
    schedule = tf.keras.optimizers.schedules.CosineDecay(
        initial_learning_rate=args.lr * 0.01, decay_steps=max(1, steps - warmup),
        warmup_target=args.lr, warmup_steps=warmup, alpha=0.01)
    model.compile(
        optimizer=tf.keras.optimizers.AdamW(learning_rate=schedule, weight_decay=args.weight_decay),
        loss=tf.keras.losses.CategoricalCrossentropy(label_smoothing=0.1),
        metrics=["accuracy", tf.keras.metrics.TopKCategoricalAccuracy(k=min(3, len(labels)), name="top3")],
    )

    weights_path = os.path.join(args.out, "best.weights.h5")
    callbacks = [
        tf.keras.callbacks.ModelCheckpoint(weights_path, monitor="val_accuracy", mode="max",
                                           save_best_only=True, save_weights_only=True, verbose=1),
        tf.keras.callbacks.EarlyStopping(monitor="val_accuracy", mode="max", patience=15,
                                         restore_best_weights=True),
        tf.keras.callbacks.CSVLogger(os.path.join(args.out, "history.csv")),
    ]
    model.fit(train_ds, validation_data=val_ds, epochs=args.epochs,
              class_weight=class_weights(train_records, labels), callbacks=callbacks)

    model.load_weights(weights_path)
    loss, acc, top3 = model.evaluate(val_ds, verbose=0)
    print(f"best val: loss={loss:.4f} acc={acc:.4f} top3={top3:.4f}")

    with open(os.path.join(args.out, "training_config.json"), "w") as f:
        json.dump({
            "labels": labels,
            "variant": args.variant,
            "image_size": image_size,
            "feature_count": spec["feature_count"],
            "feature_spec": spec,
            "val_accuracy": float(acc),
            "weights": "best.weights.h5",
        }, f, indent=2)
    print(f"saved {weights_path}")


if __name__ == "__main__":
    main()
