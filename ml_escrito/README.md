# ML detector lectoescrito

Pipeline para reentrenar el clasificador de 4 clases (`OMISION`, `CONTAMINACION`, `DISGREGACION`, `SOLDADURA`) usado por la app Flutter.

## Datos reales (tras corrección)

- Los PNG Word de `dataset_final` **sí tienen texto** (recortes ~200×80).
- Tras **deduplicar por hash**, quedan ~**167 Word únicos** + ~**591 fotos de niños** ≈ **758** útiles.
- De los ~1511 PNG Word originales, la mayoría eran **duplicados exactos** del mismo contenido.
- `SOLDADURA` casi no aparece en Word; se apoya en fotos de niños.

## Requisitos

```bash
py -3.12 -m pip install -r requirements.txt
```

## Preparar datos

```bash
py -3.12 prepare_dataset.py --sources "RUTA\dataset_final-..." "RUTA\BASE DE DATOS FOTOS..." --out data
```

## Entrenar (recomendado)

Fase 1 mixto (Word+niños) + fase 2 fine-tune solo niños; test solo niños:

```bash
py -3.12 train_two_phase.py --data data --out reports --export-tflite reports/modelo.tflite
```

## Evaluación mixto (IA + OCR + reglas)

```bash
py -3.12 calibrate_mixed.py --data data --keras reports/modelo_final.keras --out reports --tta
```

### Último resultado en `kids_test` (n=132)

| Métrica | Valor |
|---|---|
| IA sola (TFLite + TTA) | **63.6%** |
| Mixto automático (IA+reglas, sin MANUAL) | **71.3%** |
| Cobertura automática | **71.2%** |
| Revisión manual | **28.8%** |
| Mixto estricto (MANUAL = no acierto) | 50.8% |

Umbral automático (calibrado en `kids_val`): confianza ≥ **0.50** y margen ≥ **0.02**. En la app, por debajo de eso → revisión manual.

Copiar a la app:

```bash
copy reports\modelo.tflite ..\flutter_application_1\assets\model\modelo.tflite
copy data\labels.txt ..\flutter_application_1\assets\model\labels.txt
```

Preproceso Flutter: **float32 /255** (rango [0,1]) + TTA de brillo. Sin flip horizontal en train (el texto no es simétrico).

## Léxico para reglas OCR

```bash
py -3.12 extract_lexicon.py --word-dir data/phases/word_train --out reports/lexicon.json
```

La app también mantiene un léxico ampliado en `diagnostico_escrito_page.dart` (modo mixto + reglas).
