#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Convertit les cours de l'ancien format JSON (liste de cours) en fichiers .tdc.

Usage : python3 scripts/cours_json_vers_tdc.py courses_fr.json dossier/ [id ...]
Écrit dossier/<id>.tdc pour chaque cours (ou seulement les id donnés).
Un texte sans triple guillemet est écrit entre \"\"\" (lisible) ; sinon il
est écrit sur une ligne avec échappements \\n, \\" et \\\\.
"""
import json
import sys
from pathlib import Path

from traductions_tdc import texte


def valeur(v: str) -> str:
    """Bloc triple guillemet si le parseur rendra exactement le même texte."""
    lignes = v.split("\n")
    sur = (
        "\n" in v
        and '"""' not in v
        and not v.endswith('"')
        and lignes[0].strip()
        and lignes[-1].strip()
    )
    return f'"""\n{v}\n"""' if sur else texte(v)


def liste(vs: list[str]) -> str:
    return "[" + ", ".join(texte(v) for v in vs) + "]"


def cours_vers_tdc(c: dict) -> str:
    out = ["tdc-version: 2", "type: course", "", f"course {texte(c['id'])} {{"]
    for k in ("title", "description", "category", "level", "duration", "icon", "author"):
        if c.get(k) is not None:
            out.append(f"  {k}: {valeur(c[k])}")
    out.append(f"  keywords: {liste(c.get('keywords', []))}")
    for m in c["content"]:
        out += ["", f"  module {texte(m['id'])} {{"]
        for k in ("title", "duration", "content"):
            out.append(f"    {k}: {valeur(m.get(k, ''))}")
        for b in m.get("codeBlocks") or []:
            out.append(f"    codeblock {texte(b['language'])} {{")
            out.append(f"      title: {valeur(b.get('title', ''))}")
            out.append(f"      code: {valeur(b.get('code', ''))}")
            out.append("    }")
        if m.get("quiz"):
            out.append("    quiz {")
            for q in m["quiz"]:
                out.append(f"      question {texte(q['question'])} {{")
                for i, choix in enumerate(q["choices"]):
                    signe = "+" if i == q.get("correctIndex", 0) else "-"
                    out.append(f"        {signe} {texte(choix)}")
                if q.get("explanation"):
                    out.append(f"        explanation: {valeur(q['explanation'])}")
                out.append("      }")
            out.append("    }")
        out.append("  }")
    return "\n".join(out + ["}", ""])


if __name__ == "__main__":
    if len(sys.argv) < 3:
        raise SystemExit(__doc__)
    source, dossier, ids = Path(sys.argv[1]), Path(sys.argv[2]), set(sys.argv[3:])
    for c in json.loads(source.read_text(encoding="utf-8")):
        if ids and c["id"] not in ids:
            continue
        sortie = dossier / f"{c['id']}.tdc"
        sortie.write_text(cours_vers_tdc(c), encoding="utf-8")
        print(sortie)
