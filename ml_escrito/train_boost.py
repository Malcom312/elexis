#!/usr/bin/env python3
"""Prueba de entrenamiento (letterbox, más balanceo). No es el modelo de la app."""

from __future__ import annotations

import argparse
import json
import random
from pathlib import Path

import numpy as np
import tensorflow as tf
from PIL import Image
from sklearn.metrics import classification_report, confusion_matrix
from tensorflow import keras
from tensorflow.keras import layers

LABELS = ["OMISION", "CONTAMINACION", "DISGREGACION", "SOLDADURA"]
IMG_SIZE = 224
AUTOTUNE = tf.data.AUTOTUNE
SEED = 42


def set_seed(seed: int = SEED) -> None:
    random.seed(seed)
    np.random.seed(seed)
    tf.random.set_seed(seed)


def list_images(root: Path, labels: list[str]) -> list[tuple[str, int]]:
    rows: list[tuple[str, int]] = []
    for i, lab in enumerate(labels):
        d = root / lab
        if not d.is_dir():
            continue
        for p in sorted(d.glob("*")):
            if p.suffix.lower() in {".jpg", ".jpeg", ".png", ".webp"}:
                rows.append((str(p), i))
    return rows


def letterbox_rgb(path: str, size: int = IMG_SIZE) -> np.ndarray:
    """Letterbox a 224 con padding blanco, RGB float32 [0,255]."""
    im = Image.open(path).convert("RGB")
    w, h = im.size
    scale = min(size / max(w, 1), size / max(h, 1))
    nw, nh = max(1, int(w * scale)), max(1, int(h * scale))
    im = im.resize((nw, nh), Image.Resampling.BICUBIC)
    canvas = Image.new("RGB", (size, size), color=(255, 255, 255))
    ox, oy = (size - nw) // 2, (size - nh) // 2
    canvas.paste(im, (ox, oy))
    return np.asarray(canvas, dtype=np.float32)


def letterbox_gray_rgb(path: str, size: int = IMG_SIZE) -> np.ndarray:
    """Compat eval: alias a letterbox_rgb (modelo final en RGB)."""
    return letterbox_rgb(path, size)


def make_class_weights(rows: list[tuple[str, int]], labels: list[str]) -> dict[int, float]:
    counts = {i: 0 for i in range(len(labels))}
    for _, y in rows:
        counts[y] += 1
    total = sum(counts.values()) or 1
    n = len(labels)
    weights = {}
    for i, lab in enumerate(labels):
        c = max(counts[i], 1)
        boost = 1.45 if lab == "OMISION" else (1.25 if lab == "SOLDADURA" else 1.0)
        weights[i] = float(total / (n * c)) * boost
    return weights


def balance_rows(rows: list[tuple[str, int]], labels: list[str]) -> list[tuple[str, int]]:
    """Oversample hasta el máximo de la clase más grande."""
    by: dict[int, list[tuple[str, int]]] = {i: [] for i in range(len(labels))}
    for r in rows:
        by[r[1]].append(r)
    target = max(len(v) for v in by.values()) or 1
    out: list[tuple[str, int]] = []
    rng = random.Random(SEED)
    for i in range(len(labels)):
        items = by[i]
        if not items:
            continue
        out.extend(items)
        while len([x for x in out if x[1] == i]) < target:
            out.append(rng.choice(items))
    rng.shuffle(out)
    return out


def build_tf_dataset(
    rows: list[tuple[str, int]],
    num_classes: int,
    batch_size: int,
    training: bool,
) -> tf.data.Dataset:
    paths = [p for p, _ in rows]
    ys = [y for _, y in rows]

    def load_fn(path_t, y_t):
        def _py(path_b, y_b):
            path = path_b.numpy().decode("utf-8")
            img = letterbox_rgb(path)
            return img, np.int32(y_b)

        img, y = tf.py_function(_py, [path_t, y_t], [tf.float32, tf.int32])
        img.set_shape([IMG_SIZE, IMG_SIZE, 3])
        y.set_shape([])
        y_oh = tf.one_hot(y, num_classes)
        return img, y_oh

    ds = tf.data.Dataset.from_tensor_slices((paths, ys))
    if training:
        ds = ds.shuffle(buffer_size=min(len(rows), 1024), seed=SEED, reshuffle_each_iteration=True)
    ds = ds.map(load_fn, num_parallel_calls=AUTOTUNE)

    # Augmentation + /255
    if training:
        aug = keras.Sequential(
            [
                layers.RandomRotation(0.06),
                layers.RandomZoom(0.14),
                layers.RandomContrast(0.2),
                layers.RandomBrightness(0.15),
                layers.RandomTranslation(0.05, 0.05),
            ],
            name="aug",
        )

        def prep(x, y):
            x = aug(x, training=True)
            x = x / 255.0
            noise = tf.random.normal(tf.shape(x), stddev=0.02)
            x = tf.clip_by_value(x + noise, 0.0, 1.0)
            return x, y

    else:

        def prep(x, y):
            return x / 255.0, y

    ds = ds.map(prep, num_parallel_calls=AUTOTUNE)
    ds = ds.batch(batch_size).prefetch(AUTOTUNE)
    return ds


def build_model(num_classes: int):
    base = keras.applications.MobileNetV2(
        input_shape=(IMG_SIZE, IMG_SIZE, 3),
        include_top=False,
        weights="imagenet",
    )
    base.trainable = False
    inputs = keras.Input(shape=(IMG_SIZE, IMG_SIZE, 3))
    x = base(inputs, training=False)
    x = layers.GlobalAveragePooling2D()(x)
    x = layers.Dropout(0.35)(x)
    x = layers.Dense(192, activation="relu")(x)
    x = layers.Dropout(0.3)(x)
    outputs = layers.Dense(num_classes, activation="softmax")(x)
    return keras.Model(inputs, outputs), base


def evaluate(model, rows, labels, batch_size: int) -> dict:
    ds = build_tf_dataset(rows, len(labels), batch_size, training=False)
    y_true, y_pred = [], []
    for xb, yb in ds:
        probs = model.predict(xb, verbose=0)
        y_true.extend(np.argmax(yb.numpy(), axis=1).tolist())
        y_pred.extend(np.argmax(probs, axis=1).tolist())
    report = classification_report(
        y_true, y_pred, target_names=labels, output_dict=True, zero_division=0
    )
    cm = confusion_matrix(y_true, y_pred, labels=list(range(len(labels)))).tolist()
    return {
        "n": len(y_true),
        "accuracy": float(report.get("accuracy", 0)),
        "report": report,
        "confusion_matrix": cm,
    }


def export_tflite(model: keras.Model, out_path: Path) -> None:
    converter = tf.lite.TFLiteConverter.from_keras_model(model)
    converter.optimizations = [tf.lite.Optimize.DEFAULT]
    data = converter.convert()
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(data)
    print(f"TFLite: {out_path} ({len(data)} bytes)")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--data", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--batch-size", type=int, default=16)
    parser.add_argument("--phase1-epochs", type=int, default=14)
    parser.add_argument("--phase2-epochs", type=int, default=28)
    parser.add_argument("--export-tflite", default="")
    args = parser.parse_args()

    set_seed(SEED)
    data = Path(args.data)
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    labels = LABELS

    mixed = list_images(data / "splits" / "train", labels)
    kids_train = list_images(data / "phases" / "kids_train", labels)
    kids_val = list_images(data / "phases" / "kids_val", labels)
    kids_test = list_images(data / "phases" / "kids_test", labels)

    print("mixed", len(mixed), "kids_train", len(kids_train), "val", len(kids_val), "test", len(kids_test))

    mixed_bal = balance_rows(mixed, labels)
    kids_bal = balance_rows(kids_train, labels)

    model, base = build_model(len(labels))
    loss = keras.losses.CategoricalCrossentropy(label_smoothing=0.1)
    model.compile(
        optimizer=keras.optimizers.Adam(1e-3),
        loss=loss,
        metrics=["accuracy"],
    )

    train1 = build_tf_dataset(mixed_bal, len(labels), args.batch_size, training=True)
    val_ds = build_tf_dataset(kids_val, len(labels), args.batch_size, training=False)
    cw1 = make_class_weights(mixed, labels)

    ckpt = out / "boost_best.keras"
    print("=== Fase 1: mixto balanced + label smoothing ===")
    hist1 = model.fit(
        train1,
        validation_data=val_ds,
        epochs=args.phase1_epochs,
        class_weight=cw1,
        callbacks=[
            keras.callbacks.EarlyStopping(
                monitor="val_accuracy", patience=5, restore_best_weights=True
            ),
            keras.callbacks.ModelCheckpoint(ckpt, monitor="val_accuracy", save_best_only=True),
            keras.callbacks.ReduceLROnPlateau(
                monitor="val_loss", factor=0.5, patience=2, min_lr=1e-6
            ),
        ],
    )

    base.trainable = True
    for layer in base.layers[:-50]:
        layer.trainable = False
    model.compile(
        optimizer=keras.optimizers.Adam(3e-5),
        loss=loss,
        metrics=["accuracy"],
    )
    train2 = build_tf_dataset(kids_bal, len(labels), args.batch_size, training=True)
    cw2 = make_class_weights(kids_train, labels)
    print("=== Fase 2: fine-tune niños balanced ===")
    hist2 = model.fit(
        train2,
        validation_data=val_ds,
        epochs=args.phase2_epochs,
        class_weight=cw2,
        callbacks=[
            keras.callbacks.EarlyStopping(
                monitor="val_accuracy", patience=7, restore_best_weights=True
            ),
            keras.callbacks.ModelCheckpoint(ckpt, monitor="val_accuracy", save_best_only=True),
            keras.callbacks.ReduceLROnPlateau(
                monitor="val_loss", factor=0.5, patience=3, min_lr=1e-7
            ),
        ],
    )

    if ckpt.exists():
        model = keras.models.load_model(ckpt)

    metrics = evaluate(model, kids_test, labels, args.batch_size)
    print(json.dumps({"accuracy": metrics["accuracy"], "n": metrics["n"]}, indent=2))

    report = {
        "labels": labels,
        "metrics": metrics,
        "preprocess": "letterbox_rgb /255",
        "label_smoothing": 0.1,
        "history_phase1": {k: [float(x) for x in v] for k, v in hist1.history.items()},
        "history_phase2": {k: [float(x) for x in v] for k, v in hist2.history.items()},
    }
    (out / "test_kids_report.json").write_text(
        json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8"
    )
    model.save(out / "modelo_boost.keras")
    tflite_path = Path(args.export_tflite) if args.export_tflite else out / "modelo.tflite"
    export_tflite(model, tflite_path)
    (tflite_path.parent / "labels.txt").write_text("\n".join(labels) + "\n", encoding="utf-8")
    (out / "preprocess.json").write_text(
        json.dumps({"mode": "letterbox_rgb", "size": IMG_SIZE, "scale": "/255"}, indent=2),
        encoding="utf-8",
    )


if __name__ == "__main__":
    main()
