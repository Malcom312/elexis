#!/usr/bin/env python3
"""Mide el modo mixto sobre recortes de Word, donde el OCR lee mejor.

No es el resultado oficial. El oficial es kids_test (fotos de niños).
"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
import pytesseract
from PIL import Image, ImageOps

from eval_mixed import load_interpreter, predict_tflite
from rules_engine import LABELS, fuse_mixed, normalize_text, score_rules

pytesseract.pytesseract.tesseract_cmd = r"C:\Program Files\Tesseract-OCR\tesseract.exe"


def main() -> None:
    root = Path("data/phases/word_train")
    model = Path("reports/modelo.tflite")
    interp = load_interpreter(model)
    y_true, y_pred, y_ia = [], [], []
    details = []
    for lab in LABELS:
        d = root / lab
        if not d.is_dir():
            continue
        for p in sorted(d.glob("*.jpg")):
            ia = predict_tflite(interp, p, tta=False)
            im = Image.open(p).convert("L")
            im = ImageOps.autocontrast(im).resize((im.width * 4, im.height * 4))
            try:
                text = pytesseract.image_to_string(im, lang="spa", config="--psm 7")
            except Exception:
                text = pytesseract.image_to_string(im, config="--psm 7")
            text = normalize_text(text)
            regla = score_rules(text) if text else None
            label, source, conf = fuse_mixed(ia, regla)
            y_true.append(lab)
            y_pred.append(label if label != "MANUAL" else ia.diagnostico)
            y_ia.append(ia.diagnostico)
            details.append(
                {
                    "true": lab,
                    "ocr": text,
                    "ia": ia.diagnostico,
                    "regla": None if not regla else regla.diagnostico,
                    "mixed": label,
                    "source": source,
                }
            )
    ia_acc = float(np.mean([a == b for a, b in zip(y_true, y_ia)]))
    mix_acc = float(np.mean([a == b for a, b in zip(y_true, y_pred)]))
    # Regla sola cuando existe
    rule_rows = [d for d in details if d["regla"]]
    rule_acc = (
        float(np.mean([d["true"] == d["regla"] for d in rule_rows])) if rule_rows else 0.0
    )
    payload = {
        "n": len(y_true),
        "ia_accuracy": ia_acc,
        "mixed_accuracy": mix_acc,
        "rule_hit": len(rule_rows),
        "rule_accuracy_when_hit": rule_acc,
        "samples": details[:25],
    }
    Path("reports/mixed_word_report.json").write_text(
        json.dumps(payload, indent=2, ensure_ascii=False), encoding="utf-8"
    )
    print(json.dumps({k: payload[k] for k in payload if k != "samples"}, indent=2))


if __name__ == "__main__":
    main()
