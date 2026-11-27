#!/usr/bin/env python3
"""Prepara el dataset: une Word + fotos de niños, quita duplicados y parte train/val/test.

No entrena. Salida: data/phases (word_train, kids_train, kids_val, kids_test)
y data/summary.json con los conteos (758 útiles: 167 Word + 591 niños).
"""

from __future__ import annotations

import argparse
import csv
import hashlib
import json
import re
import shutil
import sys
from collections import Counter, defaultdict
from pathlib import Path

from PIL import Image
from sklearn.model_selection import train_test_split

try:
    from pillow_heif import register_heif_opener

    register_heif_opener()
    HEIF_OK = True
except Exception:
    HEIF_OK = False

if hasattr(sys.stdout, "reconfigure"):
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
        sys.stderr.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass

LABELS = ["OMISION", "CONTAMINACION", "DISGREGACION", "SOLDADURA"]
IMAGE_EXTS = {".png", ".jpg", ".jpeg", ".webp", ".bmp", ".heic", ".heif"}
NUMERIC_PNG = re.compile(r"^\d+$")


def _log(msg: str) -> None:
    try:
        print(msg)
    except UnicodeEncodeError:
        print(msg.encode("ascii", "replace").decode("ascii"))


def is_word_synthetic(path: Path, root_name: str) -> bool:
    """True si es recorte de Word (PNG numerado de dataset_final). Si no, es foto de niño."""
    if root_name != "dataset_final":
        return False
    if path.suffix.lower() != ".png":
        return False
    return bool(NUMERIC_PNG.match(path.stem))


def _tiene_tinta(im: Image.Image) -> bool:
    """True si hay trazo. Descarta hojas en blanco o bloques de un solo color."""
    gray = im.convert("L")
    # Muestreo rápido para Word 200x80 y fotos grandes.
    sample = gray.resize((min(64, gray.width), min(32, gray.height)))
    try:
        pixels = list(sample.get_flattened_data())
    except Exception:
        pixels = list(sample.getdata())
    if not pixels:
        return False
    return (max(pixels) - min(pixels)) >= 12


def safe_convert_to_rgb_jpeg(src: Path, dst: Path) -> bool:
    """Acepta Word 200x80 (~600B) y fotos reales; descarta solo basura uniforme."""
    try:
        with Image.open(src) as im:
            w, h = im.size
            if min(w, h) < 16:
                return False
            if not _tiene_tinta(im):
                return False
            im = im.convert("RGB")
            dst.parent.mkdir(parents=True, exist_ok=True)
            # Word pequeño: JPEG de calidad alta para no perder trazo fino.
            quality = 95 if max(w, h) <= 320 else 92
            im.save(dst, format="JPEG", quality=quality)
        return True
    except Exception as exc:
        _log(f"[WARN] No se pudo convertir {src.name}: {exc}")
        return False


def file_hash(path: Path, chunk: int = 1024 * 1024) -> str:
    """Huella MD5. Dos archivos con el mismo hash son el mismo contenido."""
    h = hashlib.md5()
    with path.open("rb") as f:
        while True:
            b = f.read(chunk)
            if not b:
                break
            h.update(b)
    return h.hexdigest()


def collect_sources(source_roots: list[Path]) -> list[dict]:
    """Recorre las carpetas de clase, omite PDF y duplicados, marca word o nino."""
    rows: list[dict] = []
    seen_hashes: set[str] = set()
    skipped_dup = 0
    skipped_pdf = 0

    for root in source_roots:
        if not root.exists():
            _log(f"[WARN] No existe: {root}")
            continue
        candidates = [root]
        for child in root.iterdir():
            if child.is_dir() and any((child / lab).is_dir() for lab in LABELS):
                candidates = [child]
                break

        for base in candidates:
            root_tag = (
                "dataset_final"
                if "dataset_final" in str(base).lower()
                else "base_fotos"
            )
            for label in LABELS:
                class_dir = base / label
                if not class_dir.is_dir():
                    continue
                for path in sorted(class_dir.rglob("*")):
                    if not path.is_file():
                        continue
                    ext = path.suffix.lower()
                    if ext == ".pdf":
                        skipped_pdf += 1
                        continue
                    if ext not in IMAGE_EXTS:
                        continue
                    try:
                        digest = file_hash(path)
                    except OSError as exc:
                        _log(f"[WARN] Hash fallo {path.name}: {exc}")
                        continue
                    if digest in seen_hashes:
                        skipped_dup += 1
                        continue
                    seen_hashes.add(digest)
                    source = "word" if is_word_synthetic(path, root_tag) else "nino"
                    rows.append(
                        {
                            "path": str(path.resolve()),
                            "label": label,
                            "source": source,
                            "root": root_tag,
                            "hash": digest,
                        }
                    )
    _log(f"[INFO] Duplicados omitidos: {skipped_dup}; PDF omitidos: {skipped_pdf}")
    return rows


def materialize(
    rows: list[dict],
    out_dir: Path,
    seed: int,
    test_ratio: float,
    val_ratio: float,
) -> dict:
    """Convierte a JPEG y parte las fotos de niños: train / val / test.
    Los recortes de Word van solo a word_train. El test es solo niños.
    """
    if out_dir.exists():
        shutil.rmtree(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    converted_dir = out_dir / "converted"
    splits_dir = out_dir / "splits"
    for split in ("train", "val", "test"):
        for label in LABELS:
            (splits_dir / split / label).mkdir(parents=True, exist_ok=True)

    converted_rows: list[dict] = []
    for i, row in enumerate(rows):
        src = Path(row["path"])
        dst = (
            converted_dir
            / row["source"]
            / row["label"]
            / f"{row['hash'][:12]}_{i}.jpg"
        )
        if not dst.exists():
            ok = safe_convert_to_rgb_jpeg(src, dst)
            if not ok:
                continue
        converted_rows.append({**row, "converted": str(dst)})

    kids = [r for r in converted_rows if r["source"] == "nino"]
    words = [r for r in converted_rows if r["source"] == "word"]

    by_label: dict[str, list[dict]] = defaultdict(list)
    for r in kids:
        by_label[r["label"]].append(r)

    train_kids: list[dict] = []
    val_kids: list[dict] = []
    test_kids: list[dict] = []

    for label, items in by_label.items():
        if len(items) < 5:
            if len(items) >= 2:
                test_kids.append(items[0])
                train_kids.extend(items[1:])
            else:
                train_kids.extend(items)
            continue

        rest, test = train_test_split(
            items,
            test_size=test_ratio,
            random_state=seed,
        )
        val_size = val_ratio / max(1e-9, (1.0 - test_ratio))
        if len(rest) < 4:
            train_kids.extend(rest)
            test_kids.extend(test)
            continue
        train, val = train_test_split(
            rest,
            test_size=val_size,
            random_state=seed,
        )
        train_kids.extend(train)
        val_kids.extend(val)
        test_kids.extend(test)

    def link_or_copy(rows_split: list[dict], split: str) -> None:
        for r in rows_split:
            src = Path(r["converted"])
            dst = splits_dir / split / r["label"] / src.name
            if dst.exists():
                continue
            try:
                dst.hardlink_to(src)
            except Exception:
                shutil.copy2(src, dst)

    train_rows = words + train_kids
    link_or_copy(train_rows, "train")
    link_or_copy(val_kids, "val")
    link_or_copy(test_kids, "test")

    phase_dir = out_dir / "phases"
    for phase, phase_rows in (
        ("word_train", words),
        ("kids_train", train_kids),
        ("kids_val", val_kids),
        ("kids_test", test_kids),
    ):
        for label in LABELS:
            (phase_dir / phase / label).mkdir(parents=True, exist_ok=True)
        for r in phase_rows:
            src = Path(r["converted"])
            dst = phase_dir / phase / r["label"] / src.name
            if not dst.exists():
                try:
                    dst.hardlink_to(src)
                except Exception:
                    shutil.copy2(src, dst)

    labels_path = out_dir / "labels.txt"
    labels_path.write_text("\n".join(LABELS) + "\n", encoding="utf-8")

    manifest_path = out_dir / "manifest.csv"
    with manifest_path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(
            f,
            fieldnames=["converted", "label", "source", "root", "hash", "split"],
        )
        writer.writeheader()
        split_map: dict[str, str] = {}
        for r in train_kids:
            split_map[r["hash"]] = "train_kids"
        for r in val_kids:
            split_map[r["hash"]] = "val"
        for r in test_kids:
            split_map[r["hash"]] = "test"
        for r in words:
            split_map[r["hash"]] = "train_word"
        for r in converted_rows:
            writer.writerow(
                {
                    "converted": r["converted"],
                    "label": r["label"],
                    "source": r["source"],
                    "root": r["root"],
                    "hash": r["hash"],
                    "split": split_map.get(r["hash"], ""),
                }
            )

    summary = {
        "heif_support": HEIF_OK,
        "total_converted": len(converted_rows),
        "word": len(words),
        "nino": len(kids),
        "train_total": len(train_rows),
        "train_word": len(words),
        "train_kids": len(train_kids),
        "val_kids": len(val_kids),
        "test_kids": len(test_kids),
        "by_label_total": dict(Counter(r["label"] for r in converted_rows)),
        "by_label_nino": dict(Counter(r["label"] for r in kids)),
        "by_label_word": dict(Counter(r["label"] for r in words)),
        "labels": LABELS,
        "paths": {
            "splits": str(splits_dir),
            "phases": str(phase_dir),
            "labels": str(labels_path),
            "manifest": str(manifest_path),
        },
    }
    (out_dir / "summary.json").write_text(
        json.dumps(summary, indent=2, ensure_ascii=False),
        encoding="utf-8",
    )
    _log(json.dumps(summary, indent=2, ensure_ascii=False))
    return summary


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--sources", nargs="+", required=True)
    parser.add_argument(
        "--out",
        default=str(Path(__file__).resolve().parent / "data"),
    )
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--test-ratio", type=float, default=0.22)
    parser.add_argument("--val-ratio", type=float, default=0.15)
    args = parser.parse_args()

    if not HEIF_OK:
        _log("[WARN] pillow-heif no disponible; HEIC pueden fallar.")

    rows = collect_sources([Path(p) for p in args.sources])
    _log(f"Recolectadas {len(rows)} imagenes unicas (antes de convertir).")
    materialize(
        rows,
        Path(args.out),
        seed=args.seed,
        test_ratio=args.test_ratio,
        val_ratio=args.val_ratio,
    )


if __name__ == "__main__":
    main()
