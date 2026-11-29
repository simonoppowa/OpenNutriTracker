#!/usr/bin/env python3
"""Writes assets/data/basic_foods.json from the official BLS 4.0 download.

The app bundles a short list of everyday basic foods (flour, eggs, milk,
tomatoes ...) so the food search can show one instantly and offline. Which
foods are on it, and the words people type for them, is hand-picked in
tool/basic_foods_selection.json. Everything else -- the German and English
names and every nutrient value -- is read from the BLS file here, so no
number in the bundle is typed by a person or a model.

Source: Max Rubner-Institut (2025): Bundeslebensmittelschluessel (BLS),
Version 4.0. DOI 10.25826/Data20251217-134202-0. Licence CC BY 4.0.
Download: https://www.blsdb.de -> BLS-Daten -> Download BLS-Daten.

Usage (Python 3.9+, standard library only):

    python3 tool/generate_basic_foods.py \\
        path/to/BLS_4_0_Daten_2025_DE.xlsx \\
        [tool/basic_foods_selection.json] [assets/data/basic_foods.json]

The script fails, writing nothing, when a selected code is missing from the
file or a nutrient column is not in the unit it expects -- a new BLS release
that renamed or rescaled a column must not slip into the app unnoticed.
"""

import json
import re
import sys
import zipfile
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_SELECTION = ROOT / "tool" / "basic_foods_selection.json"
DEFAULT_OUTPUT = ROOT / "assets" / "data" / "basic_foods.json"

# App field -> (BLS component code, unit in the BLS header, factor to the
# unit the app stores; see MealNutrimentsEntity). The BLS gives vitamin B6
# in micrograms, the app stores milligrams.
NUTRIENTS = {
    "kcal": ("ENERCC", "kcal", 1),
    "proteins": ("PROT625", "g", 1),
    "fat": ("FAT", "g", 1),
    "carbohydrates": ("CHO", "g", 1),
    "sugars": ("SUGAR", "g", 1),
    "fiber": ("FIBT", "g", 1),
    "saturatedFat": ("FASAT", "g", 1),
    "monounsaturatedFat": ("FAMS", "g", 1),
    "polyunsaturatedFat": ("FAPU", "g", 1),
    "cholesterol": ("CHORL", "mg", 1),
    "sodium": ("NA", "mg", 1),
    "potassium": ("K", "mg", 1),
    "magnesium": ("MG", "mg", 1),
    "calcium": ("CA", "mg", 1),
    "iron": ("FE", "mg", 1),
    "zinc": ("ZN", "mg", 1),
    "phosphorus": ("P", "mg", 1),
    "vitaminA": ("VITAA", "µg", 1),  # retinol activity equivalents
    "vitaminC": ("VITC", "mg", 1),
    "vitaminD": ("VITD", "µg", 1),
    "vitaminB6": ("VITB6", "µg", 0.001),
    "vitaminB12": ("VITB12", "µg", 1),
    "niacin": ("NIA", "mg", 1),
}

# BLS food groups N (non-alcoholic drinks) and P (alcoholic drinks) are
# logged in millilitres, everything else in grams -- the same rule the app
# applies to BLS records from the backend (MealEntity._spDefaultUnit).
BEVERAGE_GROUPS = {"N", "P"}

_NS = "{http://schemas.openxmlformats.org/spreadsheetml/2006/main}"


def _column(ref):
    n = 0
    for ch in re.match(r"[A-Z]+", ref).group(0):
        n = n * 26 + ord(ch) - 64
    return n - 1


def read_rows(path):
    """Rows of the first sheet as lists of strings (None for empty cells)."""
    with zipfile.ZipFile(path) as z:
        shared = []
        if "xl/sharedStrings.xml" in z.namelist():
            root = ET.fromstring(z.read("xl/sharedStrings.xml"))
            for si in root.findall(f"{_NS}si"):
                shared.append("".join(t.text or "" for t in si.iter(f"{_NS}t")))
        sheet = sorted(
            n for n in z.namelist() if re.fullmatch(r"xl/worksheets/sheet\d+\.xml", n)
        )[0]
        rows = []
        for _, el in ET.iterparse(z.open(sheet)):
            if el.tag != f"{_NS}row":
                continue
            cells = {}
            for c in el.findall(f"{_NS}c"):
                kind = c.get("t")
                if kind == "inlineStr":
                    value = "".join(t.text or "" for t in c.iter(f"{_NS}t"))
                else:
                    v = c.find(f"{_NS}v")
                    if v is None:
                        continue
                    value = shared[int(v.text)] if kind == "s" else v.text
                cells[_column(c.get("r"))] = value
            rows.append([cells.get(i) for i in range(max(cells) + 1)] if cells else [])
            el.clear()
        return rows


def _number(text):
    if text is None:
        return None
    try:
        return float(str(text).strip().replace(",", "."))
    except ValueError:
        return None


def _round(value):
    # Four significant digits are more than the BLS states for any value
    # and keep the bundle small.
    return float(f"{value:.4g}")


def build(bls_path, selection_path):
    rows = read_rows(bls_path)
    header = rows[0]
    index = {}
    for field, (code, unit, _) in NUTRIENTS.items():
        matches = [
            i
            for i, h in enumerate(header)
            if h and h.startswith(f"{code} ") and h.endswith("]")
        ]
        if len(matches) != 1:
            raise SystemExit(f"column for {code} not found exactly once")
        found_unit = re.search(r"\[(.+)/100g\]$", header[matches[0]])
        if not found_unit or found_unit.group(1) != unit:
            raise SystemExit(
                f"{code} is in {found_unit and found_unit.group(1)}, expected {unit}"
            )
        index[field] = matches[0]

    by_code = {r[0]: r for r in rows[1:] if r and r[0]}
    selection = json.loads(Path(selection_path).read_text(encoding="utf-8"))
    missing = [e["bls"] for e in selection["foods"] if e["bls"] not in by_code]
    if missing:
        raise SystemExit(f"not in the BLS file: {', '.join(missing)}")

    foods = []
    for entry in selection["foods"]:
        row = by_code[entry["bls"]]
        nutriments = {}
        for field, (_, _, factor) in NUTRIENTS.items():
            value = _number(row[index[field]] if index[field] < len(row) else None)
            if value is not None:
                nutriments[field] = _round(value * factor)
        if "kcal" not in nutriments:
            raise SystemExit(f"{entry['bls']} has no energy value")
        food = {
            "bls": entry["bls"],
            "names": {"de": row[1].strip(), "en": row[2].strip()},
            "terms": entry["terms"],
            "unit": "ml" if entry["bls"][0] in BEVERAGE_GROUPS else "g",
            "nutriments": nutriments,
        }
        if "portion" in entry:
            food["portion"] = entry["portion"]
        foods.append(food)

    return {
        "source": "Max Rubner-Institut (2025): Bundeslebensmittelschlüssel (BLS), "
        "Version 4.0. DOI 10.25826/Data20251217-134202-0",
        "license": "CC BY 4.0",
        "generator": "tool/generate_basic_foods.py",
        "foods": foods,
    }


def main(argv):
    if len(argv) < 2:
        raise SystemExit(__doc__)
    bls = Path(argv[1])
    selection = Path(argv[2]) if len(argv) > 2 else DEFAULT_SELECTION
    output = Path(argv[3]) if len(argv) > 3 else DEFAULT_OUTPUT
    data = build(bls, selection)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(
        json.dumps(data, ensure_ascii=False, indent=1) + "\n", encoding="utf-8"
    )
    print(f"wrote {len(data['foods'])} foods to {output}")


if __name__ == "__main__":
    main(sys.argv)
