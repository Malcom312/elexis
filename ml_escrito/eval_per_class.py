#!/usr/bin/env python3
"""Mide cada clase por separado en kids_test (IA TFLite + mixto).

TTA de brillo 1.0 / 1.12 / 0.92, igual que mixed_kids_report.json.
No reentrena y no pisa ese JSON global.
"""

from __future__ import annotations

import json
from collections import Counter
from pathlib import Path

import numpy as np
from PIL import Image, ImageEnhance
from sklearn.metrics import classification_report, confusion_matrix

from calibrate_mixed import fuse_calibrated
from rules_engine import LABELS, Pred, score_rules

try:
    import tflite_runtime.interpreter as tflite  # type: ignore
except Exception:
    import tensorflow as tf

    tflite = None

ROOT = Path(__file__).resolve().parent
IMG_SIZE = 224


def load_interpreter(model_path: Path):
    if tflite is not None:
        interp = tflite.Interpreter(model_path=str(model_path))
    else:
        interp = tf.lite.Interpreter(model_path=str(model_path))
    interp.allocate_tensors()
    return interp


def stretch(im: Image.Image) -> np.ndarray:
    return np.asarray(
        im.convert("RGB").resize((IMG_SIZE, IMG_SIZE), Image.Resampling.BILINEAR),
        dtype=np.float32,
    )


def predict_tflite(interp, path: Path) -> Pred:
    inp = interp.get_input_details()[0]
    out = interp.get_output_details()[0]
    base = Image.open(path).convert("RGB")
    views = [
        stretch(base),
        stretch(ImageEnhance.Brightness(base).enhance(1.12)),
        stretch(ImageEnhance.Brightness(base).enhance(0.92)),
    ]

    def one(img_arr: np.ndarray) -> np.ndarray:
        x = (img_arr / 255.0).astype(np.float32)
        x = np.expand_dims(x, 0)
        if inp["dtype"] == np.uint8:
            x = np.expand_dims(img_arr.astype(np.uint8), 0)
        interp.set_tensor(inp["index"], x)
        interp.invoke()
        probs = interp.get_tensor(out["index"]).flatten().astype(np.float64)
        s = probs.sum()
        if s <= 0 or abs(s - 1.0) > 0.15:
            e = np.exp(probs - probs.max())
            probs = e / e.sum()
        return probs

    probs = np.mean([one(v) for v in views], axis=0)
    order = np.argsort(probs)[::-1]
    best, second = int(order[0]), int(order[1])
    return Pred(
        diagnostico=LABELS[best],
        confianza=float(probs[best]),
        probs=[float(p) for p in probs],
        margen=float(probs[best] - probs[second]),
    )


def list_test(split_dir: Path) -> list[tuple[Path, str]]:
    rows = []
    for lab in LABELS:
        d = split_dir / lab
        if not d.is_dir():
            continue
        for p in sorted(d.glob("*")):
            if p.suffix.lower() in {".jpg", ".jpeg", ".png"}:
                rows.append((p, lab))
    return rows


def ocr_for(cache: dict[str, str], path: Path) -> str:
    rel = path.relative_to(ROOT)
    for key in (str(rel), str(rel).replace("/", "\\"), str(path)):
        if key in cache:
            return cache[key]
    return ""


def pack_class(y_true: list[str], y_pred: list[str]) -> dict:
    report = classification_report(
        y_true,
        y_pred,
        labels=LABELS,
        target_names=LABELS,
        output_dict=True,
        zero_division=0,
    )
    cm = confusion_matrix(y_true, y_pred, labels=LABELS).tolist()
    by_class = {}
    for i, lab in enumerate(LABELS):
        support = int(report[lab]["support"])
        hits = cm[i][i]
        confused = {
            LABELS[j]: int(cm[i][j]) for j in range(len(LABELS)) if j != i and cm[i][j]
        }
        by_class[lab] = {
            "n": support,
            "aciertos": hits,
            "recall": report[lab]["recall"],
            "precision": report[lab]["precision"],
            "f1": report[lab]["f1-score"],
            "se_confunde_con": confused,
        }
    return {
        "accuracy": float(report["accuracy"]),
        "n": len(y_true),
        "por_clase": by_class,
        "confusion_matrix": cm,
    }


def mixed_class_stats(rows: list[dict]) -> dict:
    out = {}
    for lab in LABELS:
        g = [r for r in rows if r["true"] == lab]
        auto = [r for r in g if r["mixed"] != "MANUAL"]
        manual = [r for r in g if r["mixed"] == "MANUAL"]
        hits = sum(1 for r in auto if r["mixed"] == lab)
        pred_auto = [r for r in rows if r["mixed"] == lab]
        tp = sum(1 for r in pred_auto if r["true"] == lab)
        out[lab] = {
            "n": len(g),
            "automaticos": len(auto),
            "manual": len(manual),
            "tasa_manual": (len(manual) / len(g)) if g else 0.0,
            "aciertos_auto": hits,
            "recall_auto": (hits / len(auto)) if auto else 0.0,
            "precision_auto": (tp / len(pred_auto)) if pred_auto else 0.0,
            "se_confunde_con": dict(Counter(r["mixed"] for r in g)),
        }
    return out


def main() -> None:
    data = ROOT / "data"
    model_path = ROOT / "reports" / "modelo.tflite"
    cache = json.loads((ROOT / "reports" / "ocr_cache.json").read_text(encoding="utf-8"))
    rows = list_test(data / "phases" / "kids_test")
    interp = load_interpreter(model_path)

    details = []
    y_true_ia, y_pred_ia = [], []
    y_true_auto, y_pred_auto = [], []
    manual = 0
    mix_hits = 0

    for i, (path, lab) in enumerate(rows, 1):
        ia = predict_tflite(interp, path)
        text = ocr_for(cache, path)
        regla = score_rules(text) if text else None
        mixed = fuse_calibrated(ia, regla, 0.50, 0.02)
        y_true_ia.append(lab)
        y_pred_ia.append(ia.diagnostico)
        if mixed == "MANUAL":
            manual += 1
        else:
            y_true_auto.append(lab)
            y_pred_auto.append(mixed)
            if mixed == lab:
                mix_hits += 1
        details.append(
            {
                "file": path.name,
                "true": lab,
                "ia": ia.diagnostico,
                "ia_conf": ia.confianza,
                "ia_margen": ia.margen,
                "mixed": mixed,
            }
        )
        if i % 20 == 0:
            print(f"{i}/{len(rows)}", flush=True)

    ia_pack = pack_class(y_true_ia, y_pred_ia)
    mix_auto_acc = mix_hits / max(len(y_true_auto), 1)
    payload = {
        "n": len(rows),
        "split": "kids_test",
        "model": "reports/modelo.tflite",
        "tta": [1.0, 1.12, 0.92],
        "ia": ia_pack,
        "mixed": {
            "auto_accuracy": mix_auto_acc,
            "coverage": len(y_true_auto) / max(len(rows), 1),
            "manual_count": manual,
            "por_clase": mixed_class_stats(details),
        },
        "note": (
            "Desglose por clase en kids_test. "
            "La cifra global publicada sigue en mixed_kids_report.json "
            "(IA 63.6%, mixto auto 71.3%)."
        ),
    }
    out = ROOT / "reports" / "per_class_kids.json"
    out.write_text(json.dumps(payload, indent=2, ensure_ascii=False), encoding="utf-8")
    print(json.dumps({
        "ia_accuracy": ia_pack["accuracy"],
        "mixed_auto_accuracy": mix_auto_acc,
        "manual": manual,
        "out": str(out),
        "por_clase_ia": {
            k: {
                "n": v["n"],
                "recall": round(v["recall"], 3),
                "precision": round(v["precision"], 3),
                "aciertos": v["aciertos"],
            }
            for k, v in ia_pack["por_clase"].items()
        },
    }, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
