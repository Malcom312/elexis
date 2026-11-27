#!/usr/bin/env python3
"""Prueba: un ajuste extra sobre el Keras ya entrenado.

No es el modelo de la app. El entregado sale de train_two_phase.py.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
import tensorflow as tf
from tensorflow import keras

from train_two_phase import (
    LABELS,
    build_dataset,
    class_counts,
    compile_model,
    evaluate_dir,
    export_tflite,
    make_class_weights,
)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--data", required=True)
    parser.add_argument("--ckpt", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--epochs", type=int, default=20)
    parser.add_argument("--batch-size", type=int, default=16)
    args = parser.parse_args()

    data = Path(args.data)
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    labels = LABELS

    kids_train = data / "phases" / "kids_train"
    kids_val = data / "phases" / "kids_val"
    kids_test = data / "phases" / "kids_test"

    model = keras.models.load_model(args.ckpt)
    # Unfreeze more
    for layer in model.layers:
        layer.trainable = True
    # Find mobilenet
    for layer in model.layers:
        if "mobilenet" in layer.name.lower() or isinstance(layer, keras.Model):
            if hasattr(layer, "layers") and len(layer.layers) > 40:
                for sub in layer.layers[:-60]:
                    sub.trainable = False

    model.compile(
        optimizer=keras.optimizers.Adam(1e-5),
        loss=keras.losses.CategoricalCrossentropy(label_smoothing=0.05),
        metrics=["accuracy"],
    )

    train_ds, _ = build_dataset(kids_train, labels, args.batch_size, True, True)
    val_ds, _ = build_dataset(kids_val, labels, args.batch_size, False, False)
    cw = make_class_weights(class_counts(kids_train, labels), labels)
    ckpt = out / "finetune_best.keras"

    model.fit(
        train_ds,
        validation_data=val_ds,
        epochs=args.epochs,
        class_weight=cw,
        callbacks=[
            keras.callbacks.EarlyStopping(
                monitor="val_accuracy", patience=6, restore_best_weights=True
            ),
            keras.callbacks.ModelCheckpoint(
                ckpt, monitor="val_accuracy", save_best_only=True
            ),
            keras.callbacks.ReduceLROnPlateau(
                monitor="val_loss", factor=0.5, patience=2, min_lr=1e-7
            ),
        ],
    )
    if ckpt.exists():
        model = keras.models.load_model(ckpt)

    metrics = evaluate_dir(model, kids_test, labels, args.batch_size)
    print(json.dumps({"accuracy": metrics["accuracy"], "n": metrics["n"]}, indent=2))
    (out / "test_kids_report.json").write_text(
        json.dumps({"labels": labels, "metrics": metrics}, indent=2),
        encoding="utf-8",
    )
    export_tflite(model, out / "modelo.tflite")
    (out / "labels.txt").write_text("\n".join(labels) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
