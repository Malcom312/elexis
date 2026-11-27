#!/usr/bin/env python3
"""Intenta bajar DysList (errores de dislexia) para el léxico.

No es el dataset de las 758 fotos. Si la URL falla, no inventa pares.
"""

from __future__ import annotations

import argparse
import csv
import gzip
import io
import json
import re
import urllib.error
import urllib.request
from pathlib import Path

URLS = [
    "http://grupoweb.upf.es/WRG/resources/DysWebxia/DysList_resource.csv.gz",
    "https://grupoweb.upf.es/WRG/resources/DysWebxia/DysList_resource.csv.gz",
    "https://www.luzrello.com/dyslist.html",
]

ACCENT = str.maketrans("áéíóúü", "aeiouu")
WORD = re.compile(r"^[a-zñ]{3,8}$")
PHRASE = re.compile(r"^[a-zñ]+(?: [a-zñ]+){1,2}$")


def fetch(url: str, timeout: int = 25) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": "elexis-dyslist/1.0"})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read()


def normalize(text: str) -> str:
    text = text.lower().translate(ACCENT)
    text = re.sub(r"[^a-zñ\s]", "", text)
    return re.sub(r"\s+", " ", text).strip()


def simple_insert(obs: str, tgt: str) -> bool:
    if len(obs) != len(tgt) + 1:
        return False
    i = j = 0
    skipped = False
    while i < len(obs) and j < len(tgt):
        if obs[i] == tgt[j]:
            i += 1
            j += 1
        elif not skipped:
            skipped = True
            i += 1
        else:
            return False
    return True


def row_texts(row: dict[str, str]) -> tuple[str, str, str]:
    lowered = {k.lower().strip(): (v or "").strip() for k, v in row.items()}
    kind = ""
    for key in ("type", "error_type", "tipo", "operation", "edit"):
        if key in lowered:
            kind = lowered[key].lower()
            break
    target = error = ""
    for key in ("target", "correct", "intended", "word", "forma_correcta"):
        if key in lowered and lowered[key]:
            target = lowered[key]
            break
    for key in ("error", "misspelling", "incorrect", "typo", "forma_error"):
        if key in lowered and lowered[key]:
            error = lowered[key]
            break
    if not target or not error:
        values = [v for v in lowered.values() if v]
        if len(values) >= 2 and not target:
            target, error = values[0], values[1]
    return kind, target, error


def filter_pairs(rows: list[dict[str, str]], cap: int) -> dict:
    palabras: list[str] = []
    frases: list[str] = []
    seen_p: set[str] = set()
    seen_f: set[str] = set()
    for row in rows:
        kind, raw_target, raw_error = row_texts(row)
        target = normalize(raw_target)
        error = normalize(raw_error)
        if not target or not error or target == error:
            continue
        kind_ok = any(tok in kind for tok in ("omis", "delet", "insert", "inser", "adici"))
        compact_t = target.replace(" ", "")
        compact_e = error.replace(" ", "")
        omission = simple_insert(compact_t, compact_e)
        insertion = simple_insert(compact_e, compact_t)
        if kind and not kind_ok and not (omission or insertion):
            continue
        if not (omission or insertion):
            continue
        if " " in target and " " not in error and PHRASE.match(target):
            if target not in seen_f:
                seen_f.add(target)
                frases.append(target)
            continue
        if WORD.match(target) and target not in seen_p:
            seen_p.add(target)
            palabras.append(target)
        if len(palabras) >= cap and len(frases) >= 40:
            break
    return {
        "status": "ok",
        "palabras": palabras[:cap],
        "frases": frases[:40],
        "note": "Solo formas correctas de omisión o inserción. El error no entra al léxico.",
    }


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", required=True)
    parser.add_argument("--cap", type=int, default=120)
    args = parser.parse_args()
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    errors: list[str] = []
    for url in URLS:
        try:
            blob = fetch(url)
        except Exception as exc:
            errors.append(f"{url}: {exc}")
            continue
        if url.endswith(".gz") or blob[:2] == b"\x1f\x8b":
            blob = gzip.decompress(blob)
        text = blob.decode("utf-8", errors="replace")
        if "<html" in text[:500].lower():
            errors.append(f"{url}: HTML, no CSV")
            continue
        reader = csv.DictReader(io.StringIO(text))
        rows = list(reader)
        if not rows:
            errors.append(f"{url}: CSV vacío")
            continue
        payload = filter_pairs(rows, args.cap)
        payload["source"] = url
        payload["rows"] = len(rows)
        out.write_text(json.dumps(payload, indent=2, ensure_ascii=False), encoding="utf-8")
        print(f"palabras={len(payload['palabras'])} frases={len(payload['frases'])}")
        return
    payload = {
        "status": "unavailable",
        "palabras": [],
        "frases": [],
        "errors": errors,
        "note": "La URL oficial no responde. No se inventan pares.",
    }
    out.write_text(json.dumps(payload, indent=2, ensure_ascii=False), encoding="utf-8")
    raise SystemExit("DysList no descargable")


if __name__ == "__main__":
    main()
