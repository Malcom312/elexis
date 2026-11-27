#!/usr/bin/env python3
"""Reglas sobre el texto del OCR: omisión, contaminación, disgregación, soldadura.

Espejo de la app (diagnostico_decision.dart). No entrena. Puntúa el error
cuando el texto se puede leer, y fuse_mixed lo junta con la predicción de la red.
"""

from __future__ import annotations

import re
from dataclasses import dataclass

LABELS = ["OMISION", "CONTAMINACION", "DISGREGACION", "SOLDADURA"]

PALABRAS = {
    "casa", "perro", "mesa", "luna", "gato", "del", "al", "sol", "mar", "flor",
    "agua", "papa", "mama", "nino", "nina", "escuela", "amigo", "amiga", "libro",
    "lapiz", "rojo", "azul", "verde", "uno", "dos", "tres", "pan", "leche",
    "queso", "huevo", "mano", "pie", "ojo", "boca", "pelo", "cama", "silla",
    "puerta", "ventana", "arbol", "pato", "vaca", "pez", "oso", "rana", "loro",
    "auto", "tren", "avion", "bola", "dado", "caja", "vaso", "plato", "taza",
    "jugo", "fresa", "pera", "uva", "lima", "nube", "lluvia", "fuego", "hielo",
    "dia", "noche", "hola", "adios", "bien", "mal", "grande", "chico", "alto",
    "bajo", "carro", "barro", "jarro", "letra", "palabra", "frase", "cuento",
    "clase", "profe", "hermano", "hermana", "el", "la", "mi", "tu", "yo",
    "un", "una", "los", "las", "con", "sin", "para", "por", "en", "de", "a",
    "sapo", "lobo", "leon", "sopa", "bebe", "nene", "nena", "cole",
    "pinta", "lee", "escribe", "pata", "caro", "libra", "flor",
}

FRASES = {
    "la casa", "el perro", "de el", "a el", "el gato", "la mesa", "mi mama",
    "mi papa", "el sol", "la luna", "la flor", "el mar", "el libro", "mi amigo",
    "la escuela", "el agua", "un gato", "una casa", "el pato", "la vaca",
    "mi nino", "mi nina", "el auto", "la nube", "el pez", "la rana",
    # Disgregaciones frecuentes vistas en Word/OCR
    "ga to", "pe rro", "lu na", "si lla", "nu be", "pa to", "car ro",
    "me sa", "ca sa", "li bro", "ta za", "flo r",
}

# Umbrales calibrables (espejo Dart, OMISION más permisivo).
UMBRALES_IA = {
    "OMISION": 0.62,
    "CONTAMINACION": 0.70,
    "DISGREGACION": 0.66,
    "SOLDADURA": 0.72,
}
UMBRALES_REGLA = {
    "OMISION": 0.68,
    "CONTAMINACION": 0.80,
    "DISGREGACION": 0.74,
    "SOLDADURA": 0.80,
}
MARGEN_IA = 0.10
MARGEN_REGLA_SOBRE_IA = 0.04


@dataclass
class Pred:
    diagnostico: str
    confianza: float
    probs: list[float]
    margen: float


@dataclass
class Regla:
    diagnostico: str
    confianza: float
    texto: str = ""


def normalize_text(text: str) -> str:
    text = text.lower()
    text = re.sub(r"[^a-záéíóúñü\s]", "", text)
    text = re.sub(r"\s+", " ", text).strip()
    # quitar acentos simples
    trans = str.maketrans("áéíóúü", "aeiouu")
    return text.translate(trans)


def levenshtein(a: str, b: str) -> int:
    if a == b:
        return 0
    if not a:
        return len(b)
    if not b:
        return len(a)
    prev = list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        cur = [i]
        for j, cb in enumerate(b, 1):
            ins, delete, sub = cur[j - 1] + 1, prev[j] + 1, prev[j - 1] + (ca != cb)
            cur.append(min(ins, delete, sub))
        prev = cur
    return prev[-1]


def closest_word(compact: str) -> tuple[str, int] | None:
    best = None
    best_d = 99
    for w in PALABRAS:
        if abs(len(w) - len(compact)) > 2:
            continue
        d = levenshtein(compact, w)
        if d < best_d:
            best_d = d
            best = w
    if best is None or best_d > 2:
        return None
    return best, best_d


def is_simple_insertion(obs: str, tgt: str) -> bool:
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


def is_simple_deletion(obs: str, tgt: str) -> bool:
    return is_simple_insertion(tgt, obs)


def allowed_repeat(word: str) -> bool:
    return bool(re.search(r"(ll|rr|cc)", word))


def score_rules(text: str) -> Regla | None:
    """Lee el texto y, si parece un error de las cuatro clases, devuelve esa regla."""
    norm = normalize_text(text)
    if not norm:
        return None
    compact = norm.replace(" ", "")
    if compact in PALABRAS or norm in FRASES:
        # texto correcto del léxico → no error
        if " " not in norm:
            return None
        if norm in FRASES:
            return None

    if len(compact) < 2 or len(compact) > 28:
        if compact not in PALABRAS:
            return None

    cmp = closest_word(compact)
    candidates: list[Regla] = []

    # DISGREGACION
    if " " in norm:
        tokens = [t for t in norm.split(" ") if t]
        if len(tokens) >= 2 and norm not in FRASES:
            short = any(len(t) <= 3 for t in tokens)
            if compact in PALABRAS and short:
                candidates.append(Regla("DISGREGACION", 0.93, norm))
            elif cmp and cmp[1] == 0 and short:
                candidates.append(Regla("DISGREGACION", 0.90, norm))
            elif cmp and cmp[1] <= 1 and short and len(compact) >= 3:
                candidates.append(Regla("DISGREGACION", 0.84, norm))

    # CONTAMINACION
    if len(compact) >= 3 and compact not in PALABRAS:
        rep = bool(re.search(r"(.)\1+", compact)) and not allowed_repeat(compact)
        if rep:
            conf = 0.95 if cmp and cmp[1] <= 2 else 0.90
            candidates.append(Regla("CONTAMINACION", conf, norm))
        elif cmp and cmp[1] <= 2 and len(compact) > len(cmp[0]):
            if is_simple_insertion(compact, cmp[0]):
                candidates.append(Regla("CONTAMINACION", 0.90, norm))
            else:
                candidates.append(Regla("CONTAMINACION", 0.76, norm))

    # OMISION
    if cmp and compact not in PALABRAS and len(compact) < len(cmp[0]) and cmp[1] <= 2:
        if is_simple_deletion(compact, cmp[0]):
            candidates.append(Regla("OMISION", 0.91, norm))
        elif cmp[1] == 1:
            candidates.append(Regla("OMISION", 0.84, norm))
        else:
            candidates.append(Regla("OMISION", 0.76, norm))

    # SOLDADURA
    if " " not in norm and compact not in PALABRAS:
        for frase in FRASES:
            if frase.replace(" ", "") == compact:
                candidates.append(Regla("SOLDADURA", 0.96, norm))
                break
        vocab = set(PALABRAS)
        for frase in FRASES:
            vocab.update(frase.split())
        for i in range(2, max(3, len(compact) - 1)):
            left, right = compact[:i], compact[i:]
            if left in vocab and right in vocab:
                candidates.append(Regla("SOLDADURA", 0.88, norm))
                break

    if not candidates:
        return None
    candidates.sort(key=lambda r: r.confianza, reverse=True)
    best = candidates[0]
    minimo = 0.62 if cmp and cmp[1] <= 1 else 0.65
    if best.confianza < minimo:
        return None
    return best


def reglas_aportan(regla: Regla | None, ia: Pred | None) -> bool:
    if regla is None:
        return False
    umbral = UMBRALES_REGLA.get(regla.diagnostico, 0.8)
    if regla.confianza < umbral:
        return False
    if ia is None:
        return True
    if regla.diagnostico == ia.diagnostico:
        return True
    if ia.diagnostico == "DISGREGACION" and ia.confianza >= 0.95:
        return regla.confianza >= umbral + MARGEN_REGLA_SOBRE_IA
    if regla.confianza >= umbral + MARGEN_REGLA_SOBRE_IA:
        return True
    return regla.confianza >= ia.confianza + 0.08


def fuse_mixed(ia: Pred | None, regla: Regla | None) -> tuple[str, str, float]:
    """Junta la red y la regla. Si ninguna es clara, el resultado es MANUAL."""
    """
    Returns (label_or_MANUAL, source, confidence).
    Evita MANUAL salvo empate extremo sin senal util (para maximizar aciertos automaticos).
    """
    aporta = reglas_aportan(regla, ia)
    ia_confiable = (
        ia is not None
        and ia.confianza >= UMBRALES_IA.get(ia.diagnostico, 0.75)
        and (ia.margen >= MARGEN_IA or ia.confianza >= 0.85)
    )

    # Coincidencia regla+IA
    if (
        regla is not None
        and ia is not None
        and regla.diagnostico == ia.diagnostico
        and regla.confianza >= UMBRALES_REGLA.get(regla.diagnostico, 0.8) - 0.05
    ):
        return regla.diagnostico, "REGLAS+IA", max(regla.confianza, ia.confianza)

    # DISGREGACION muy alta: regla puede corregir; si no, IA
    if ia is not None and ia.diagnostico == "DISGREGACION" and ia.confianza >= 0.95:
        if aporta and regla is not None:
            return regla.diagnostico, "REGLAS", regla.confianza
        return ia.diagnostico, "IA", ia.confianza

    if aporta and regla is not None and ia is not None and regla.diagnostico == ia.diagnostico:
        return regla.diagnostico, "REGLAS", regla.confianza

    if aporta and regla is not None and ia is not None and regla.diagnostico != ia.diagnostico:
        if not ia_confiable and regla.confianza >= UMBRALES_REGLA.get(regla.diagnostico, 0.8) + MARGEN_REGLA_SOBRE_IA:
            return regla.diagnostico, "REGLAS", regla.confianza
        return ia.diagnostico, "IA", ia.confianza

    if aporta and regla is not None and ia is None:
        return regla.diagnostico, "REGLAS", regla.confianza

    if ia is not None:
        return ia.diagnostico, "IA" if ia_confiable else "IA_BAJA", ia.confianza
    if regla is not None:
        return regla.diagnostico, "REGLAS", regla.confianza
    return "MANUAL", "MANUAL", 0.0
