#!/usr/bin/env python3
"""Mide la red + OCR + reglas y fija los umbrales del modo mixto.

Ajusta en kids_val (confianza ≥ 0,50 y margen ≥ 0,02).
El 63,6 % de reports/mixed_kids_report.json sale de aquí, sobre kids_test (132 fotos).
"""

from __future__ import annotations

import argparse
import json
import os
from pathlib import Path

import numpy as np
from PIL import Image, ImageEnhance, ImageFilter, ImageOps
from sklearn.metrics import classification_report, confusion_matrix

from rules_engine import LABELS, Pred, fuse_mixed, score_rules

os.environ.setdefault("TF_CPP_MIN_LOG_LEVEL", "2")

IMG_SIZE = 224


def list_split(root: Path) -> list[tuple[Path, str]]:
    rows = []
    for lab in LABELS:
        d = root / lab
        if not d.is_dir():
            continue
        for p in sorted(d.glob("*")):
            if p.suffix.lower() in {".jpg", ".jpeg", ".png", ".webp"}:
                rows.append((p, lab))
    return rows


def load_rgb_stretch(path: Path, size: int = IMG_SIZE) -> np.ndarray:
    im = Image.open(path).convert("RGB").resize((size, size), Image.Resampling.BILINEAR)
    return np.asarray(im, dtype=np.float32)


def tta_views(path: Path) -> list[np.ndarray]:
    """Varias lecturas de la misma foto (brillo, contraste, recorte) y se promedian."""
    base = Image.open(path).convert("RGB")
    views = [
        base.resize((IMG_SIZE, IMG_SIZE), Image.Resampling.BILINEAR),
        ImageEnhance.Brightness(base).enhance(1.12).resize(
            (IMG_SIZE, IMG_SIZE), Image.Resampling.BILINEAR
        ),
        ImageEnhance.Contrast(base).enhance(1.15).resize(
            (IMG_SIZE, IMG_SIZE), Image.Resampling.BILINEAR
        ),
    ]
    # recorte central leve (zoom)
    w, h = base.size
    m = int(min(w, h) * 0.06)
    if w > 2 * m and h > 2 * m:
        crop = base.crop((m, m, w - m, h - m)).resize(
            (IMG_SIZE, IMG_SIZE), Image.Resampling.BILINEAR
        )
        views.append(crop)
    return [np.asarray(v, dtype=np.float32) for v in views]


def softmax(x: np.ndarray) -> np.ndarray:
    e = np.exp(x - x.max(axis=-1, keepdims=True))
    return e / e.sum(axis=-1, keepdims=True)


def to_pred(probs: np.ndarray) -> Pred:
    probs = np.asarray(probs, dtype=np.float64).flatten()
    s = probs.sum()
    if s <= 0 or abs(s - 1.0) > 0.15:
        probs = softmax(probs[None, :])[0]
    order = np.argsort(probs)[::-1]
    best, second = int(order[0]), int(order[1] if len(order) > 1 else order[0])
    return Pred(
        diagnostico=LABELS[best],
        confianza=float(probs[best]),
        probs=[float(p) for p in probs],
        margen=float(probs[best] - probs[second]),
    )


def predict_keras(model, path: Path, use_tta: bool) -> Pred:
    if use_tta:
        batch = np.stack([v / 255.0 for v in tta_views(path)], axis=0)
        probs = model.predict(batch, verbose=0).mean(axis=0)
    else:
        x = np.expand_dims(load_rgb_stretch(path) / 255.0, 0)
        probs = model.predict(x, verbose=0)[0]
    return to_pred(probs)


def ocr_image(path: Path) -> str:
    try:
        import pytesseract  # type: ignore
    except Exception:
        return ""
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
        scale = 3 if min(im.size) < 160 else 2
        im = im.resize((im.width * scale, im.height * scale), Image.Resampling.BICUBIC)
        try:
            text = pytesseract.image_to_string(im, lang="spa+eng", config="--psm 6")
        except Exception:
            text = pytesseract.image_to_string(im, config="--psm 6")
        return " ".join(text.split())
    except Exception:
        return ""


def load_ocr_cache(cache_path: Path) -> dict[str, str]:
    if cache_path.exists():
        return json.loads(cache_path.read_text(encoding="utf-8"))
    return {}


def ensure_ocr(rows: list[tuple[Path, str]], cache_path: Path) -> dict[str, str]:
    cache = load_ocr_cache(cache_path)
    dirty = False
    for i, (path, _) in enumerate(rows, 1):
        key = str(path)
        if key in cache:
            continue
        cache[key] = ocr_image(path)
        dirty = True
        if i % 20 == 0:
            print(f"OCR {i}/{len(rows)}", flush=True)
            cache_path.write_text(json.dumps(cache, ensure_ascii=False), encoding="utf-8")
    if dirty:
        cache_path.write_text(json.dumps(cache, ensure_ascii=False), encoding="utf-8")
    return cache


def metrics_for(y_true: list[str], y_pred: list[str]) -> dict:
    auto_t, auto_p = [], []
    manual = 0
    correct = 0
    for t, p in zip(y_true, y_pred):
        if p == "MANUAL":
            manual += 1
            continue
        auto_t.append(t)
        auto_p.append(p)
        if t == p:
            correct += 1
    n = len(y_true)
    auto_n = len(auto_p)
    return {
        "n": n,
        "strict_acc": correct / max(n, 1),
        "auto_acc": (sum(a == b for a, b in zip(auto_t, auto_p)) / max(auto_n, 1)) if auto_n else 0.0,
        "coverage": auto_n / max(n, 1),
        "manual_rate": manual / max(n, 1),
        "manual_count": manual,
        "correct_auto": correct,
    }


def fuse_calibrated(ia: Pred, regla, min_conf: float, min_margin: float) -> str:
    """
    Alta precisión automática (cobertura máxima con auto_acc ≥ 70% en val):
    - IA por encima de umbral → aceptar.
    - Coincidencia IA+regla → aceptar aunque la IA esté un poco bajo umbral.
    - Regla muy fuerte solo si la IA está dudosa.
    - Resto → MANUAL.
    """
    agree = regla is not None and regla.diagnostico == ia.diagnostico
    if ia.confianza >= min_conf and ia.margen >= min_margin:
        return ia.diagnostico
    if agree and regla.confianza >= 0.70:
        return ia.diagnostico
    if (
        regla is not None
        and regla.confianza >= 0.90
        and ia.confianza < 0.48
        and ia.margen < 0.08
    ):
        return regla.diagnostico
    return "MANUAL"


def sweep(val_items: list[tuple[Pred, object, str]]) -> tuple[float, float, dict]:
    best = None
    best_key = None
    for min_conf in np.arange(0.34, 0.72, 0.02):
        for min_margin in (0.02, 0.04, 0.06, 0.08, 0.10, 0.12):
            preds = [fuse_calibrated(ia, regla, float(min_conf), min_margin) for ia, regla, _ in val_items]
            trues = [t for _, _, t in val_items]
            m = metrics_for(trues, preds)
            # Entre puntos con auto_acc ≥ 70%, maximizar cobertura (no precisión extra).
            hit = 1 if m["auto_acc"] >= 0.70 and m["coverage"] >= 0.45 else 0
            score = (
                hit,
                m["coverage"] if hit else m["auto_acc"],
                m["auto_acc"],
                m["strict_acc"],
            )
            if best is None or score > best_key:
                best_key = score
                best = (float(min_conf), min_margin, m)
    assert best is not None
    return best[0], best[1], best[2]


def export_float_tflite(keras_path: Path, out_path: Path) -> None:
    import tensorflow as tf

    model = tf.keras.models.load_model(keras_path)
    converter = tf.lite.TFLiteConverter.from_keras_model(model)
    # Sin cuantizar: conserva más accuracy (tamaño ~9 MB, como el modelo original).
    data = converter.convert()
    out_path.write_bytes(data)
    print(f"TFLite float: {out_path} ({len(data)} bytes)")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--data", required=True)
    parser.add_argument("--keras", default="")
    parser.add_argument("--out", required=True)
    parser.add_argument("--tta", action="store_true")
    parser.add_argument("--export-tflite", default="")
    args = parser.parse_args()

    data = Path(args.data)
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    import tensorflow as tf
    from tensorflow import keras

    keras_path = Path(args.keras) if args.keras else out / "modelo_final.keras"
    model = keras.models.load_model(keras_path)

    splits = {
        "val": list_split(data / "phases" / "kids_val"),
        "test": list_split(data / "phases" / "kids_test"),
    }
    ocr_cache = ensure_ocr(
        splits["val"] + splits["test"],
        out / "ocr_cache.json",
    )

    packed: dict[str, list[tuple[Pred, object, str]]] = {}
    ia_acc: dict[str, float] = {}
    for name, rows in splits.items():
        items = []
        y_true, y_pred = [], []
        for path, lab in rows:
            ia = predict_keras(model, path, args.tta)
            text = ocr_cache.get(str(path), "")
            regla = score_rules(text) if text else None
            items.append((ia, regla, lab))
            y_true.append(lab)
            y_pred.append(ia.diagnostico)
        packed[name] = items
        ia_acc[name] = float(np.mean([a == b for a, b in zip(y_true, y_pred)]))
        print(f"IA {name}: {ia_acc[name]:.4f} n={len(rows)} tta={args.tta}", flush=True)

    min_conf, min_margin, val_m = sweep(packed["val"])
    print("best val thresholds", min_conf, min_margin, val_m)

    reports = {}
    details_test = []
    for name, items in packed.items():
        preds = [fuse_calibrated(ia, regla, min_conf, min_margin) for ia, regla, _ in items]
        trues = [t for _, _, t in items]
        m = metrics_for(trues, preds)
        mix_default = [fuse_mixed(ia, regla)[0] for ia, regla, _ in items]
        m_default = metrics_for(trues, mix_default)
        y_ia = [ia.diagnostico for ia, _, _ in items]
        reports[name] = {
            "ia_accuracy": ia_acc[name],
            "ia_report": classification_report(
                trues, y_ia, labels=LABELS, target_names=LABELS, output_dict=True, zero_division=0
            ),
            "ia_cm": confusion_matrix(trues, y_ia, labels=LABELS).tolist(),
            "mixed_calibrated": m,
            "mixed_default_fuse": m_default,
            "thresholds": {"min_conf": min_conf, "min_margin": min_margin},
        }
        if name == "test":
            for (ia, regla, lab), pred in zip(items, preds):
                details_test.append(
                    {
                        "true": lab,
                        "ia": ia.diagnostico,
                        "ia_conf": ia.confianza,
                        "ia_margen": ia.margen,
                        "regla": None if regla is None else {"d": regla.diagnostico, "c": regla.confianza},
                        "mixed": pred,
                    }
                )

    payload = {
        "tta": args.tta,
        "keras": str(keras_path),
        "val": reports["val"],
        "test": reports["test"],
        "note": "Calibración de umbrales en kids_val; métrica final en kids_test. MANUAL no cuenta como acierto estricto.",
    }
    (out / "mixed_kids_report.json").write_text(
        json.dumps(payload, indent=2, ensure_ascii=False), encoding="utf-8"
    )
    (out / "mixed_details.json").write_text(
        json.dumps(details_test, indent=2, ensure_ascii=False), encoding="utf-8"
    )
    print(json.dumps({"ia_test": reports["test"]["ia_accuracy"], "mixed_test": reports["test"]["mixed_calibrated"], "mixed_default": reports["test"]["mixed_default_fuse"]}, indent=2))

    if args.export_tflite:
        export_float_tflite(keras_path, Path(args.export_tflite))


if __name__ == "__main__":
    main()
