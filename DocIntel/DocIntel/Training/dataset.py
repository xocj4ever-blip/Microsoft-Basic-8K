"""Loads the dataset written by the DocIntel app (Build Dataset tab)."""
import json
import os
import random
from collections import defaultdict

import numpy as np
import tensorflow as tf

SUPPORTED_ENCODER_VERSION = 1


def load_dataset_dir(dataset_dir):
    with open(os.path.join(dataset_dir, "feature_spec.json")) as f:
        spec = json.load(f)
    if spec.get("encoder_version") != SUPPORTED_ENCODER_VERSION:
        raise ValueError(f"feature_spec encoder_version {spec.get('encoder_version')} "
                         f"!= {SUPPORTED_ENCODER_VERSION}; rebuild the dataset with the current app.")
    with open(os.path.join(dataset_dir, "labels.json")) as f:
        labels = json.load(f)
    records = []
    with open(os.path.join(dataset_dir, "manifest.jsonl")) as f:
        for line in f:
            line = line.strip()
            if line:
                records.append(json.loads(line))
    if not records:
        raise ValueError("manifest.jsonl is empty")
    n = spec["feature_count"]
    for r in records:
        if len(r["features"]) != n:
            raise ValueError(f"record {r['id']} has {len(r['features'])} features, expected {n}")
    return spec, labels, records


def split_by_source(records, val_fraction=0.2, seed=42):
    """Train/val split that keeps all pages of one source document together
    (so multi-page PDFs can't leak between train and val), stratified per class."""
    rng = random.Random(seed)
    sources = defaultdict(set)
    for r in records:
        sources[r["label"]].add(r["source"])
    val_sources = set()
    for label, srcs in sources.items():
        srcs = sorted(srcs)
        rng.shuffle(srcs)
        k = int(round(len(srcs) * val_fraction))
        if len(srcs) >= 2:
            k = max(1, min(k, len(srcs) - 1))
        else:
            k = 0
        val_sources.update((label, s) for s in srcs[:k])
    train = [r for r in records if (r["label"], r["source"]) not in val_sources]
    val = [r for r in records if (r["label"], r["source"]) in val_sources]
    return train, val


def class_weights(records, labels):
    counts = np.zeros(len(labels))
    index = {l: i for i, l in enumerate(labels)}
    for r in records:
        counts[index[r["label"]]] += 1
    counts = np.maximum(counts, 1)
    w = counts.sum() / (len(labels) * counts)
    return {i: float(w[i]) for i in range(len(labels))}


def make_tf_dataset(records, labels, dataset_dir, image_size, batch_size, training):
    index = {l: i for i, l in enumerate(labels)}
    paths = [os.path.join(dataset_dir, "images", r["image"]) for r in records]
    feats = np.asarray([r["features"] for r in records], dtype=np.float32)
    ys = np.asarray([index[r["label"]] for r in records], dtype=np.int32)
    num_classes = len(labels)

    ds = tf.data.Dataset.from_tensor_slices((paths, feats, ys))
    if training:
        ds = ds.shuffle(len(records), reshuffle_each_iteration=True)

    def load(path, feat, y):
        img = tf.io.decode_png(tf.io.read_file(path), channels=3)
        img = tf.image.resize(img, (image_size, image_size))  # no-op when sizes already match
        img = tf.cast(img, tf.float32) / 255.0                 # Core ML ImageType uses scale=1/255
        if training:
            img, feat = augment(img, feat, image_size)
        return {"image": img, "ocr_features": feat}, tf.one_hot(y, num_classes)

    ds = ds.map(load, num_parallel_calls=tf.data.AUTOTUNE)
    return ds.batch(batch_size, drop_remainder=False).prefetch(tf.data.AUTOTUNE)


def augment(img, feat, image_size):
    # Photometric jitter (scans vs. phone photos).
    img = tf.image.random_brightness(img, 0.1)
    img = tf.image.random_contrast(img, 0.8, 1.2)
    # Small translation: pad with white (matches the letterbox) and random-crop back.
    pad = image_size // 16
    img = tf.pad(img, [[pad, pad], [pad, pad], [0, 0]], constant_values=1.0)
    img = tf.image.random_crop(img, (image_size, image_size, 3))
    img = tf.clip_by_value(img, 0.0, 1.0)
    # OCR-feature dropout + noise so the model can't over-trust any single token.
    keep = tf.cast(tf.random.uniform(tf.shape(feat)) > 0.1, tf.float32)
    feat = feat * keep + tf.random.normal(tf.shape(feat), stddev=0.01)
    return img, feat
