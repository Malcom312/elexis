#!/usr/bin/env python3
"""Entrena el clasificador de 4 clases y exporta modelo.tflite para la app.

Fase 1: MobileNetV2 congelado, Word + niños, 12 épocas, lr 1e-3.
Fase 2: últimas 40 capas, solo fotos de niños, lr 5e-5.
Sin voltear en horizontal (el texto no es simétrico). Imagen 224×224 a color.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
import tensorflow as tf
from sklearn.metrics import classification_report, confusion_matrix
from tensorflow import keras
from tensorflow.keras import layers

LABELS = ["OMISION", "CONTAMINACION", "DISGREGACION", "SOLDADURA"]
IMG_SIZE = (224, 224)
AUTOTUNE = tf.data.AUTOTUNE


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
    """Más peso a la clase con menos fotos. Soldadura lleva un extra (1.35)."""
    total = sum(counts.values()) or 1
    n = len(labels)
    weights = {}
    for i, lab in enumerate(labels):
        c = max(counts.get(lab, 0), 1)
        # Extra boost for SOLDADURA
        boost = 1.35 if lab == "SOLDADURA" else 1.0
        weights[i] = float(total / (n * c)) * boost
    return weights


def build_dataset(
    root: Path,
    labels: list[str],
    batch_size: int,
    training: bool,
    shuffle: bool,
) -> tuple[tf.data.Dataset, int]:
    class_names = labels
    # image_dataset_from_directory expects class folder order; force labels order
    ds = keras.utils.image_dataset_from_directory(
        root,
        labels="inferred",
        label_mode="categorical",
        class_names=class_names,
        image_size=IMG_SIZE,
        batch_size=batch_size,
        shuffle=shuffle,
        seed=42,
    )
    # Alineado con Flutter: float32 en [0,1] (/255).
    normalization = layers.Rescaling(1.0 / 255.0)

    if training:
        # Variamos rotación, zoom, contraste y brillo. No volteamos: una letra al revés no es la misma.
        aug = keras.Sequential(
            [
                layers.RandomRotation(0.05),
                layers.RandomZoom(0.12),
                layers.RandomContrast(0.18),
                layers.RandomBrightness(0.12),
                layers.RandomTranslation(0.04, 0.04),
            ],
            name="augmentation",
        )

        def prep(x, y):
            x = aug(x, training=True)
            x = normalization(x)
            noise = tf.random.normal(tf.shape(x), mean=0.0, stddev=0.02)
            x = tf.clip_by_value(x + noise, 0.0, 1.0)
            return x, y

    else:

        def prep(x, y):
            return normalization(x), y

    ds = ds.map(prep, num_parallel_calls=AUTOTUNE)
    ds = ds.prefetch(AUTOTUNE)
    # Count files
    n = sum(class_counts(root, labels).values())
    return ds, n


def build_model(num_classes: int) -> keras.Model:
    """Red: MobileNetV2 de ImageNet + cabeza de 4 clases (softmax)."""
    base = keras.applications.MobileNetV2(
        input_shape=IMG_SIZE + (3,),
        include_top=False,
        weights="imagenet",
    )
    base.trainable = False
    inputs = keras.Input(shape=IMG_SIZE + (3,))
    # Inputs already scaled to [0,1] in dataset pipeline
    x = base(inputs, training=False)
    x = layers.GlobalAveragePooling2D()(x)
    x = layers.Dropout(0.25)(x)
    x = layers.Dense(128, activation="relu")(x)
    x = layers.Dropout(0.2)(x)
    outputs = layers.Dense(num_classes, activation="softmax")(x)
    model = keras.Model(inputs, outputs)
    return model, base


def compile_model(model: keras.Model, lr: float) -> None:
    model.compile(
        optimizer=keras.optimizers.Adam(learning_rate=lr),
        loss=keras.losses.CategoricalCrossentropy(label_smoothing=0.08),
        metrics=["accuracy"],
    )


def evaluate_dir(
    model: keras.Model,
    root: Path,
    labels: list[str],
    batch_size: int,
) -> dict:
    ds, n = build_dataset(root, labels, batch_size, training=False, shuffle=False)
    y_true = []
    y_pred = []
    for xb, yb in ds:
        probs = model.predict(xb, verbose=0)
        y_true.extend(np.argmax(yb.numpy(), axis=1).tolist())
        y_pred.extend(np.argmax(probs, axis=1).tolist())
    report = classification_report(
        y_true,
        y_pred,
        target_names=labels,
        output_dict=True,
        zero_division=0,
    )
    cm = confusion_matrix(y_true, y_pred, labels=list(range(len(labels)))).tolist()
    acc = float(report.get("accuracy", 0.0))
    return {
        "n": n,
        "accuracy": acc,
        "report": report,
        "confusion_matrix": cm,
    }


def export_tflite(model: keras.Model, out_path: Path) -> None:
    # Keep softmax in graph for cleaner Dart path; Dart still normalizes if needed.
    converter = tf.lite.TFLiteConverter.from_keras_model(model)
    converter.optimizations = [tf.lite.Optimize.DEFAULT]
    tflite_model = converter.convert()
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(tflite_model)
    print(f"TFLite guardado: {out_path} ({len(tflite_model)} bytes)")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--data", required=True, help="Salida de prepare_dataset.py")
    parser.add_argument("--out", default=str(Path(__file__).resolve().parent / "reports"))
    parser.add_argument("--batch-size", type=int, default=16)
    parser.add_argument("--phase1-epochs", type=int, default=12)
    parser.add_argument("--phase2-epochs", type=int, default=20)
    parser.add_argument("--export-tflite", default="")
    args = parser.parse_args()

    data = Path(args.data)
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    labels = load_labels(data / "labels.txt")

    word_dir = data / "phases" / "word_train"
    kids_train = data / "phases" / "kids_train"
    kids_val = data / "phases" / "kids_val"
    kids_test = data / "phases" / "kids_test"
    mixed_train = data / "splits" / "train"  # Word + kids_train

    val_dir = kids_val if sum(class_counts(kids_val, labels).values()) > 0 else kids_test

    print("=== Conteos ===")
    print("word", class_counts(word_dir, labels))
    print("mixed_train", class_counts(mixed_train, labels))
    print("kids_train", class_counts(kids_train, labels))
    print("kids_val", class_counts(kids_val, labels))
    print("kids_test", class_counts(kids_test, labels))

    model, base = build_model(len(labels))
    compile_model(model, lr=1e-3)

    val_ds, _ = build_dataset(val_dir, labels, args.batch_size, training=False, shuffle=False)

    # Fase 1: Word + niños, base congelada. Así no se queda solo con letra de Word.
    phase1_dir = mixed_train if sum(class_counts(mixed_train, labels).values()) > 0 else kids_train
    phase1_ds, _ = build_dataset(
        phase1_dir, labels, args.batch_size, training=True, shuffle=True
    )
    cw1 = make_class_weights(class_counts(phase1_dir, labels), labels)
    ckpt1 = out / "phase1_best.keras"
    print("=== Fase 1: pretrain mixto (Word+niños) ===")
    hist1 = model.fit(
        phase1_ds,
        validation_data=val_ds,
        epochs=args.phase1_epochs,
        class_weight=cw1,
        callbacks=[
            keras.callbacks.EarlyStopping(
                monitor="val_accuracy", patience=4, restore_best_weights=True
            ),
            keras.callbacks.ModelCheckpoint(
                ckpt1, monitor="val_accuracy", save_best_only=True
            ),
            keras.callbacks.ReduceLROnPlateau(
                monitor="val_accuracy", factor=0.5, patience=2, min_lr=1e-6
            ),
        ],
    )

    # Fase 2: descongela las últimas 40 capas y afina solo con fotos de niños.
    base.trainable = True
    for layer in base.layers[:-40]:
        layer.trainable = False
    compile_model(model, lr=5e-5)

    kids_ds, _ = build_dataset(
        kids_train, labels, args.batch_size, training=True, shuffle=True
    )
    cw_kids = make_class_weights(class_counts(kids_train, labels), labels)
    ckpt2 = out / "phase2_best.keras"
    print("=== Fase 2: fine-tune niños ===")
    hist2 = model.fit(
        kids_ds,
        validation_data=val_ds,
        epochs=args.phase2_epochs,
        class_weight=cw_kids,
        callbacks=[
            keras.callbacks.EarlyStopping(
                monitor="val_accuracy", patience=6, restore_best_weights=True
            ),
            keras.callbacks.ModelCheckpoint(
                ckpt2, monitor="val_accuracy", save_best_only=True
            ),
            keras.callbacks.ReduceLROnPlateau(
                monitor="val_accuracy", factor=0.5, patience=2, min_lr=1e-7
            ),
        ],
    )

    # Mide solo en fotos de niños (kids_test). Ese número no es el 63,6 % de la app:
    # el 63,6 % sale de calibrate_mixed.py con TFLite y TTA.
    print("=== Evaluación test niños ===")
    metrics = evaluate_dir(model, kids_test, labels, args.batch_size)
    print(json.dumps({"accuracy": metrics["accuracy"], "n": metrics["n"]}, indent=2))

    report_path = out / "test_kids_report.json"
    report_path.write_text(
        json.dumps(
            {
                "labels": labels,
                "metrics": metrics,
                "history_phase1": {
                    k: [float(x) for x in v]
                    for k, v in (hist1.history.items() if hist1 is not None else [])
                },
                "history_phase2": {k: [float(x) for x in v] for k, v in hist2.history.items()},
                "note": "Fase1 mixto Word+ninos; fase2 solo ninos. Sin flip horizontal. PNG Word unicas tras dedupe (~167).",
            },
            indent=2,
            ensure_ascii=False,
        ),
        encoding="utf-8",
    )

    final_keras = out / "modelo_final.keras"
    model.save(final_keras)

    tflite_path = Path(args.export_tflite) if args.export_tflite else out / "modelo.tflite"
    export_tflite(model, tflite_path)

    # Also write labels next to tflite
    (tflite_path.parent / "labels.txt").write_text("\n".join(labels) + "\n", encoding="utf-8")
    print(f"Reporte: {report_path}")


if __name__ == "__main__":
    main()
