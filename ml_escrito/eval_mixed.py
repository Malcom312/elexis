#!/usr/bin/env python3
"""Vuelve a medir en kids_test: red sola y modo mixto (TFLite + OCR + reglas).

No entrena. Sirve para repetir la cifra sin tocar el modelo.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter, ImageOps
from sklearn.metrics import classification_report, confusion_matrix

from rules_engine import LABELS, Pred, fuse_mixed, score_rules
from calibrate_mixed import fuse_calibrated

try:
    import tflite_runtime.interpreter as tflite  # type: ignore
except Exception:
    import tensorflow as tf

    tflite = None


def load_interpreter(model_path: Path):
    if tflite is not None:
        interp = tflite.Interpreter(model_path=str(model_path))
    else:
        interp = tf.lite.Interpreter(model_path=str(model_path))
    interp.allocate_tensors()
    return interp


def stretch_rgb(path: str, size: int = 224) -> np.ndarray:
    """Mismo resize que keras.image_dataset_from_directory (stretch)."""
    im = Image.open(path).convert("RGB").resize((size, size), Image.Resampling.BILINEAR)
    return np.asarray(im, dtype=np.float32)


def predict_tflite(interp, image_path: Path, tta: bool = True) -> Pred:
    inp = interp.get_input_details()[0]
    out = interp.get_output_details()[0]

    def one(img_arr: np.ndarray) -> np.ndarray:
        x = (img_arr / 255.0).astype(np.float32)
        x = np.expand_dims(x, 0)
        if inp["dtype"] == np.uint8:
            x = img_arr.astype(np.uint8)
            x = np.expand_dims(x, 0)
        interp.set_tensor(inp["index"], x)
        interp.invoke()
        probs = interp.get_tensor(out["index"]).flatten().astype(np.float64)
        s = probs.sum()
        if s <= 0 or abs(s - 1.0) > 0.15:
            e = np.exp(probs - probs.max())
            probs = e / e.sum()
        return probs

    base = stretch_rgb(str(image_path))
    probs_list = [one(base)]
    if tta:
        for factor in (0.92, 1.08):
            probs_list.append(one(np.clip(base * factor, 0, 255)))
        # ligera traslación circular
        probs_list.append(one(np.roll(base, 3, axis=0)))
    probs = np.mean(probs_list, axis=0)
    order = np.argsort(probs)[::-1]
    best, second = order[0], order[1] if len(order) > 1 else order[0]
    return Pred(
        diagnostico=LABELS[best] if best < len(LABELS) else f"C{best}",
        confianza=float(probs[best]),
        probs=[float(p) for p in probs],
        margen=float(probs[best] - probs[second]),
    )


def ocr_quality_ok(text: str) -> bool:
    if not text:
        return False
    compact = re.sub(r"\s+", "", text)
    if len(compact) < 2:
        return False
    letters = sum(1 for c in compact if c.isalpha())
    return letters / max(len(compact), 1) >= 0.6


def ocr_image(path: Path) -> str:
    try:
        import pytesseract  # type: ignore
    except Exception:
        return ""
    # Windows default install path
    for candidate in (
        r"C:\Program Files\Tesseract-OCR\tesseract.exe",
        r"C:\Program Files (x86)\Tesseract-OCR\tesseract.exe",
    ):
        if Path(candidate).exists():
            pytesseract.pytesseract.tesseract_cmd = candidate
            break
    try:
        im = Image.open(path).convert("L")
        im = ImageOps.autocontrast(im)
        im = im.filter(ImageFilter.SHARPEN)
        im = im.resize((im.width * 2, im.height * 2), Image.Resampling.BICUBIC)
        for cfg in ("--psm 6", "--psm 7", "--psm 11"):
            try:
                text = pytesseract.image_to_string(im, lang="spa+eng", config=cfg)
            except Exception:
                text = pytesseract.image_to_string(im, config=cfg)
            text = text.strip()
            if len(text.replace(" ", "")) >= 2:
                return text
        return ""
    except Exception:
        return ""


def list_test(root: Path) -> list[tuple[Path, str]]:
    rows = []
    for lab in LABELS:
        d = root / lab
        if not d.is_dir():
            continue
        for p in sorted(d.glob("*")):
            if p.suffix.lower() in {".jpg", ".jpeg", ".png"}:
                rows.append((p, lab))
    return rows


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--data", required=True)
    parser.add_argument("--model", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--split", default="kids_test", help="phases/<split>")
    args = parser.parse_args()

    test_dir = Path(args.data) / "phases" / args.split
    rows = list_test(test_dir)
    if not rows:
        # fallback: converted/word
        alt = Path(args.data) / "converted" / "word"
        if args.split.startswith("word") and alt.exists():
            rows = []
            for lab in LABELS:
                d = alt / lab
                if d.is_dir():
                    for p in sorted(d.glob("*.jpg")):
                        rows.append((p, lab))
        if not rows:
            print("No images", file=sys.stderr)
            sys.exit(1)

    interp = load_interpreter(Path(args.model))
    y_true_ia, y_pred_ia = [], []
    y_true_mix, y_pred_mix = [], []
    manual = 0
    details = []

    for path, lab in rows:
        ia = predict_tflite(interp, path)
        text = ocr_image(path)
        regla = score_rules(text) if text and ocr_quality_ok(text) else None
        label, source, conf = fuse_mixed(ia, regla)
        calibrated = fuse_calibrated(ia, regla, 0.50, 0.02)
        if calibrated == "MANUAL":
            label, source = "MANUAL", "MANUAL"
        else:
            label, source = calibrated, "AUTO"

        y_true_ia.append(lab)
        y_pred_ia.append(ia.diagnostico)

        if label == "MANUAL":
            manual += 1
            # MANUAL no cuenta como acierto
            y_true_mix.append(lab)
            y_pred_mix.append("__MANUAL__")
        else:
            y_true_mix.append(lab)
            y_pred_mix.append(label)

        details.append(
            {
                "file": path.name,
                "true": lab,
                "ia": ia.diagnostico,
                "ia_conf": ia.confianza,
                "ia_margen": ia.margen,
                "ocr": text[:80],
                "regla": None if regla is None else {
                    "d": regla.diagnostico,
                    "c": regla.confianza,
                },
                "mixed": label,
                "source": source,
                "conf": conf,
            }
        )

    # IA metrics
    ia_report = classification_report(
        y_true_ia, y_pred_ia, labels=LABELS, target_names=LABELS, output_dict=True, zero_division=0
    )
    # Mixed: only auto predictions for accuracy of classified; also overall where MANUAL=wrong
    auto_idx = [i for i, p in enumerate(y_pred_mix) if p != "__MANUAL__"]
    if auto_idx:
        yt = [y_true_mix[i] for i in auto_idx]
        yp = [y_pred_mix[i] for i in auto_idx]
        mix_auto_acc = float(np.mean([a == b for a, b in zip(yt, yp)]))
        mix_report = classification_report(
            yt, yp, labels=LABELS, target_names=LABELS, output_dict=True, zero_division=0
        )
    else:
        mix_auto_acc = 0.0
        mix_report = {}

    # Strict: MANUAL counts as incorrect
    mix_strict_acc = float(
        np.mean([t == p for t, p in zip(y_true_mix, y_pred_mix) if p != "__MANUAL__"] + [False] * manual)
        if (len(auto_idx) + manual) else 0
    )
    # Better strict formula
    correct = sum(1 for t, p in zip(y_true_mix, y_pred_mix) if p != "__MANUAL__" and t == p)
    mix_strict_acc = correct / max(len(rows), 1)

    # Among decisions that are automatic, accuracy; coverage
    coverage = len(auto_idx) / max(len(rows), 1)

    payload = {
        "n": len(rows),
        "ia_accuracy": float(ia_report.get("accuracy", 0)),
        "ia_report": ia_report,
        "mixed_strict_accuracy": mix_strict_acc,
        "mixed_auto_accuracy": mix_auto_acc,
        "mixed_coverage": coverage,
        "manual_rate": manual / max(len(rows), 1),
        "manual_count": manual,
        "mixed_report_auto_only": mix_report,
        "ia_cm": confusion_matrix(y_true_ia, y_pred_ia, labels=LABELS).tolist(),
        "details_sample": details[:30],
        "details_all_path_note": "full details truncated; see details_full if written",
    }
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(payload, indent=2, ensure_ascii=False), encoding="utf-8")
    (out.parent / "mixed_details.json").write_text(
        json.dumps(details, indent=2, ensure_ascii=False), encoding="utf-8"
    )
    print(
        json.dumps(
            {
                "ia_accuracy": payload["ia_accuracy"],
                "mixed_strict_accuracy": mix_strict_acc,
                "mixed_auto_accuracy": mix_auto_acc,
                "coverage": coverage,
                "manual_rate": payload["manual_rate"],
            },
            indent=2,
        )
    )


if __name__ == "__main__":
    main()
