#!/usr/bin/env python3
"""Saca palabras escolares de los recortes de Word para alimentar las reglas.

Une un vocabulario base con lo que el OCR lee en word_train. No clasifica fotos.
"""

from __future__ import annotations

import argparse
import json
import re
from collections import Counter
from pathlib import Path

from PIL import Image, ImageOps, ImageFilter

# Léxico escolar base (lectoescritura infantil) — se une a lo detectado.
BASE_VOCAB = [
    "casa", "perro", "mesa", "luna", "gato", "sol", "mar", "flor", "agua",
    "papa", "mama", "nino", "nina", "escuela", "amigo", "libro", "lapiz",
    "rojo", "azul", "verde", "uno", "dos", "tres", "del", "al", "el", "la",
    "mi", "tu", "yo", "pan", "leche", "queso", "huevo", "mano", "pie",
    "ojo", "boca", "pelo", "cama", "silla", "puerta", "ventana", "arbol",
    "pato", "vaca", "pez", "oso", "rana", "loro", "auto", "tren", "avion",
    "bola", "dado", "caja", "vaso", "plato", "taza", "jugo", "soda",
    "fresa", "pera", "uva", "lima", "nube", "lluvia", "fuego", "hielo",
    "dia", "noche", "hora", "semana", "mes", "ano", "hola", "adios",
    "si", "no", "bien", "mal", "grande", "chico", "alto", "bajo",
    "carro", "barro", "jarro", "letra", "palabra", "frase", "cuento",
    "clase", "profe", "amigo", "amiga", "hermano", "hermana",
]

BASE_FRASES = [
    "la casa", "el perro", "de el", "a el", "el gato", "la mesa",
    "mi mama", "mi papa", "el sol", "la luna", "la flor", "el mar",
    "el libro", "mi amigo", "la escuela", "el agua", "un gato", "una casa",
]


def try_ocr_word(path: Path) -> str | None:
    """OCR opcional con pytesseract; si no está, None."""
    try:
        import pytesseract  # type: ignore
    except Exception:
        return None
    try:
        im = Image.open(path).convert("L")
        im = ImageOps.autocontrast(im)
        im = im.filter(ImageFilter.SHARPEN)
        # Upscale Word 200x80 para OCR
        im = im.resize((im.width * 4, im.height * 4), Image.Resampling.NEAREST)
        text = pytesseract.image_to_string(im, lang="spa+eng", config="--psm 7")
        text = text.lower()
        text = re.sub(r"[^a-záéíóúñü\s]", "", text)
        text = re.sub(r"\s+", " ", text).strip()
        return text or None
    except Exception:
        return None


def guess_base_from_error(text: str, vocab: set[str]) -> list[str]:
    """Heurística: si OCR ve 'librro' o 'ga to', acercar a vocabulario."""
    found: list[str] = []
    compact = text.replace(" ", "")
    if not compact:
        return found
    # coincidencia exacta de tokens
    for tok in text.split():
        if tok in vocab:
            found.append(tok)
    # si compacto está cerca de una palabra (edits simples)
    for w in vocab:
        if abs(len(w) - len(compact)) > 2:
            continue
        # misma raíz por prefijo/sufijo
        if compact.startswith(w[: max(2, len(w) - 1)]) or w.startswith(
            compact[: max(2, len(compact) - 1)]
        ):
            found.append(w)
            continue
        # repetición de letra (contaminacion): libro -> librro
        if re.sub(r"(.)\1+", r"\1", compact) == w:
            found.append(w)
    return found


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--word-dir", required=True, help="phases/word_train o converted/word")
    parser.add_argument("--out", required=True)
    parser.add_argument("--max-samples", type=int, default=400)
    args = parser.parse_args()

    word_dir = Path(args.word_dir)
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)

    vocab = set(BASE_VOCAB)
    frases = set(BASE_FRASES)
    ocr_hits = Counter()
    files = sorted(word_dir.rglob("*.jpg")) + sorted(word_dir.rglob("*.png"))
    files = files[: args.max_samples]

    for i, path in enumerate(files):
        text = try_ocr_word(path)
        if not text:
            continue
        ocr_hits[text] += 1
        for w in guess_base_from_error(text, vocab | set(BASE_VOCAB)):
            vocab.add(w)
        # frases de 2 tokens
        parts = text.split()
        if len(parts) == 2:
            frases.add(f"{parts[0]} {parts[1]}")

    payload = {
        "palabras": sorted(vocab),
        "frases": sorted(frases),
        "ocr_samples": ocr_hits.most_common(40),
        "n_scanned": len(files),
        "note": "Sin pytesseract, se usa solo BASE_VOCAB ampliado.",
    }
    out.write_text(json.dumps(payload, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"Wrote {out} palabras={len(vocab)} frases={len(frases)}")


if __name__ == "__main__":
    main()
