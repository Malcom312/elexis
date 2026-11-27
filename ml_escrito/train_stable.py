#!/usr/bin/env python3
"""Prueba de una sola fase. Lo dejamos atrás: el producto usa train_two_phase.py."""

from __future__ import annotations

import argparse
import json
import random
from pathlib import Path

import numpy as np
import tensorflow as tf
from sklearn.metrics import classification_report, confusion_matrix
from tensorflow import keras
from tensorflow.keras import layers

LABELS = ["OMISION", "CONTAMINACION", "DISGREGACION", "SOLDADURA"]
IMG_SIZE = (224, 224)
AUTOTUNE = tf.data.AUTOTUNE
SEED = 42


def set_seed(seed: int = SEED) -> None:
    random.seed(seed)
    np.random.seed(seed)
    tf.random.set_seed(seed)


def load_labels(path: Path | None) -> list[str]:
    if path and path.exists():
        labs = [ln.strip() for ln in path.read_text(encoding="utf-8").splitlines() if ln.strip()]
        if labs:
            return labs
    return LABELS


def class_counts(dir_path: Path, labels: list[str]) -> dict[str, int]:
    counts = {}
    for lab in labels:
        p = dir_path / lab
        counts[lab] = len(list(p.glob("*.jpg"))) + len(list(p.glob("*.jpeg"))) + len(
            list(p.glob("*.png"))
        )
    return counts


def make_class_weights(counts: dict[str, int], labels: list[str]) -> dict[int, float]:
    total = sum(counts.values()) or 1
    n = len(labels)
    weights = {}
    for i, lab in enumerate(labels):
        c = max(counts.get(lab, 0), 1)
        boost = 1.2 if lab == "SOLDADURA" else 1.0
        weights[i] = float(total / (n * c)) * boost
    return weights


def build_dataset(
    root: Path,
    labels: list[str],
    batch_size: int,
    training: bool,
) -> tf.data.Dataset:
    ds = keras.utils.image_dataset_from_directory(
        root,
        labels="inferred",
        label_mode="categorical",
        class_names=labels,
        image_size=IMG_SIZE,
        batch_size=batch_size,
        shuffle=training,
        seed=SEED,
    )
    # App Flutter: /255 → [0,1]
    norm = layers.Rescaling(1.0 / 255.0)
    if training:
        aug = keras.Sequential(
            [
                layers.RandomRotation(0.05),
                layers.RandomZoom(0.12),
                layers.RandomContrast(0.15),
                layers.RandomBrightness(0.12),
            ],
            name="aug",
        )

        def prep(x, y):
            x = aug(x, training=True)
            return norm(x), y

    else:

        def prep(x, y):
            return norm(x), y

    return ds.map(prep, num_parallel_calls=AUTOTUNE).prefetch(AUTOTUNE)


def build_model(num_classes: int):
    base = keras.applications.MobileNetV2(
        input_shape=IMG_SIZE + (3,),
        include_top=False,
        weights="imagenet",
    )
    base.trainable = False
    inputs = keras.Input(shape=IMG_SIZE + (3,))
    x = base(inputs, training=False)
    x = layers.GlobalAveragePooling2D()(x)
    x = layers.Dropout(0.3)(x)
    x = layers.Dense(160, activation="relu")(x)
    x = layers.Dropout(0.25)(x)
    outputs = layers.Dense(num_classes, activation="softmax")(x)
    return keras.Model(inputs, outputs), base


def evaluate_dir(model, root: Path, labels: list[str], batch_size: int) -> dict:
    ds = build_dataset(root, labels, batch_size, training=False)
    y_true, y_pred = [], []
    for xb, yb in ds:
        probs = model.predict(xb, verbose=0)
        y_true.extend(np.argmax(yb.numpy(), axis=1).tolist())
        y_pred.extend(np.argmax(probs, axis=1).tolist())
    report = classification_report(
        y_true, y_pred, target_names=labels, output_dict=True, zero_division=0
    )
    cm = confusion_matrix(y_true, y_pred, labels=list(range(len(labels)))).tolist()
    return {"n": len(y_true), "accuracy": float(report.get("accuracy", 0)), "report": report, "confusion_matrix": cm}


def export_tflite(model: keras.Model, out_path: Path) -> None:
    converter = tf.lite.TFLiteConverter.from_keras_model(model)
    converter.optimizations = [tf.lite.Optimize.DEFAULT]
    data = converter.convert()
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(data)
    print(f"TFLite guardado: {out_path} ({len(data)} bytes)")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--data", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--batch-size", type=int, default=16)
    parser.add_argument("--head-epochs", type=int, default=15)
    parser.add_argument("--ft-epochs", type=int, default=25)
    parser.add_argument("--export-tflite", default="")
    args = parser.parse_args()

    set_seed(SEED)
    data = Path(args.data)
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    labels = load_labels(data / "labels.txt")

    # Preferir splits unificados: train puede ser kids+word; val/test solo kids.
    train_dir = data / "splits" / "train"
    val_dir = data / "splits" / "val"
    test_dir = data / "splits" / "test"
    if sum(class_counts(train_dir, labels).values()) == 0:
        train_dir = data / "phases" / "kids_train"
        val_dir = data / "phases" / "kids_val"
        test_dir = data / "phases" / "kids_test"

    print("train", class_counts(train_dir, labels))
    print("val", class_counts(val_dir, labels))
    print("test", class_counts(test_dir, labels))

    train_ds = build_dataset(train_dir, labels, args.batch_size, training=True)
    val_ds = build_dataset(val_dir, labels, args.batch_size, training=False)
    cw = make_class_weights(class_counts(train_dir, labels), labels)

    model, base = build_model(len(labels))
    model.compile(
        optimizer=keras.optimizers.Adam(1e-3),
        loss="categorical_crossentropy",
        metrics=["accuracy"],
    )

    ckpt = out / "best.keras"
    print("=== Entrenar cabeza (base congelada) ===")
    hist1 = model.fit(
        train_ds,
        validation_data=val_ds,
        epochs=args.head_epochs,
        class_weight=cw,
        callbacks=[
            keras.callbacks.EarlyStopping(
                monitor="val_accuracy", patience=5, restore_best_weights=True
            ),
            keras.callbacks.ModelCheckpoint(
                ckpt, monitor="val_accuracy", save_best_only=True
            ),
            keras.callbacks.ReduceLROnPlateau(
                monitor="val_loss", factor=0.5, patience=2, min_lr=1e-6
            ),
        ],
    )

    # Fine-tune últimas capas
    base.trainable = True
    for layer in base.layers[:-30]:
        layer.trainable = False
    model.compile(
        optimizer=keras.optimizers.Adam(5e-5),
        loss="categorical_crossentropy",
        metrics=["accuracy"],
    )
    print("=== Fine-tune parcial ===")
    hist2 = model.fit(
        train_ds,
        validation_data=val_ds,
        epochs=args.ft_epochs,
        class_weight=cw,
        callbacks=[
            keras.callbacks.EarlyStopping(
                monitor="val_accuracy", patience=7, restore_best_weights=True
            ),
            keras.callbacks.ModelCheckpoint(
                ckpt, monitor="val_accuracy", save_best_only=True
            ),
            keras.callbacks.ReduceLROnPlateau(
                monitor="val_loss", factor=0.5, patience=3, min_lr=1e-7
            ),
        ],
    )

    # Cargar mejor checkpoint si existe
    if ckpt.exists():
        model = keras.models.load_model(ckpt)

    metrics = evaluate_dir(model, test_dir, labels, args.batch_size)
    print(json.dumps({"accuracy": metrics["accuracy"], "n": metrics["n"]}, indent=2))

    report = {
        "labels": labels,
        "metrics": metrics,
        "history_head": {k: [float(x) for x in v] for k, v in hist1.history.items()},
        "history_ft": {k: [float(x) for x in v] for k, v in hist2.history.items()},
        "preprocess": "float32 /255 [0,1]",
    }
    (out / "test_kids_report.json").write_text(
        json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8"
    )
    model.save(out / "modelo_final.keras")

    tflite_path = Path(args.export_tflite) if args.export_tflite else out / "modelo.tflite"
    export_tflite(model, tflite_path)
    (tflite_path.parent / "labels.txt").write_text("\n".join(labels) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
