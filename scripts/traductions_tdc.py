#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Lecture et écriture des traductions de l'interface au format .tdc.

Usage : python3 scripts/traductions_tdc.py ancien/it.json [...]
Convertit une traduction de l'ancien format JSON : écrit <code>.tdc à côté
(le JSON n'est pas supprimé). Le module sert aussi à translate_app.py.
"""
import json
import re
import sys
from pathlib import Path

CLE = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")


def texte(v: str) -> str:
    v = v.replace("\\", "\\\\").replace('"', '\\"')
    v = v.replace("\n", "\\n").replace("\t", "\\t").replace("\r", "\\r")
    return f'"{v}"'


def cle(k: str) -> str:
    return k if CLE.fullmatch(k) else texte(k)


def ecrire(arbre: dict, retrait: int = 1) -> list[str]:
    lignes = []
    pad = "  " * retrait
    for k, v in arbre.items():
        if isinstance(v, dict):
            lignes.append(f"{pad}{cle(k)} {{")
            lignes.extend(ecrire(v, retrait + 1))
            lignes.append(f"{pad}}}")
        elif isinstance(v, str):
            lignes.append(f"{pad}{cle(k)}: {texte(v)}")
        else:
            raise SystemExit(f"valeur non texte pour {k!r} : {v!r}")
    return lignes


def vers_tdc(code: str, arbre: dict) -> str:
    corps = ["tdc-version: 2", "type: translations", "", f'translations "{code}" {{']
    return "\n".join(corps + ecrire(arbre) + ["}", ""])


JETON = re.compile(r'\s+|#[^\n]*|//[^\n]*|"((?:[^"\\\n]|\\.)*)"|([A-Za-z_][\w.-]*)|([{}:])')
ECHAPPE = {"n": "\n", "t": "\t", "r": "\r"}


def lire_tdc(source: str) -> dict:
    """Inverse de vers_tdc (même grammaire que TdcDslParser.parseTranslations)."""
    debut = re.search(r"^translations\b", source, re.MULTILINE)
    if not debut:
        raise ValueError("bloc translations absent")
    jetons, pos = [], debut.start()
    while pos < len(source):
        m = JETON.match(source, pos)
        if not m:
            raise ValueError(f"caractère inattendu à la position {pos}")
        pos = m.end()
        if m.group(1) is not None:
            jetons.append(("s", re.sub(r"\\(.)", lambda e: ECHAPPE.get(e[1], e[1]), m[1])))
        elif m.group(2):
            jetons.append(("i", m[2]))
        elif m.group(3):
            jetons.append((m[3], m[3]))
    i = 2 if len(jetons) > 1 and jetons[1][0] == "s" else 1

    def bloc(i: int) -> tuple[dict, int]:
        if jetons[i][0] != "{":
            raise ValueError("{ attendu")
        i, arbre = i + 1, {}
        while jetons[i][0] != "}":
            sorte, k = jetons[i]
            if sorte not in ("i", "s") or k in arbre:
                raise ValueError(f"clé invalide ou en double : {k!r}")
            i += 1
            if jetons[i][0] == "{":
                arbre[k], i = bloc(i)
                continue
            if jetons[i][0] == ":":
                i += 1
            if jetons[i][0] != "s":
                raise ValueError(f"texte attendu après {k!r}")
            arbre[k], i = jetons[i][1], i + 1
        return arbre, i + 1

    try:
        arbre, i = bloc(i)
    except IndexError:
        raise ValueError("bloc non fermé") from None
    if i != len(jetons):
        raise ValueError("contenu après le bloc translations")
    return arbre


def convertir(chemin: Path) -> Path:
    arbre = json.loads(chemin.read_text(encoding="utf-8"))
    sortie = chemin.with_suffix(".tdc")
    sortie.write_text(vers_tdc(chemin.stem, arbre), encoding="utf-8")
    return sortie


if __name__ == "__main__":
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    for a in sys.argv[1:]:
        print(convertir(Path(a)))
