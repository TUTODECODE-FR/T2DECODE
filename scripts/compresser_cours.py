#!/usr/bin/env python3
"""Compresse les cours .tdc embarqués dans l'application.

Les sources restent assets/courses/<langue>/*.tdc ; l'application embarque
assets/cours-compresses/<langue>/*.tdc.gz. Apple refuse un fichier d'asset
dont le contenu ressemble à du code exécutable (erreur 90035), ce que la
compression supprime.

Usage : python3 scripts/compresser_cours.py [--verifier]
"""
from __future__ import annotations

import gzip
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCES = ROOT / 'assets' / 'courses'
CIBLE = ROOT / 'assets' / 'cours-compresses'
LANGUES = ('fr', 'en')


def sources() -> list[tuple[Path, Path]]:
    paires = []
    for langue in LANGUES:
        dossier = SOURCES / langue
        if not dossier.is_dir():
            continue
        for src in sorted(dossier.glob('*.tdc')):
            paires.append((src, CIBLE / langue / (src.name + '.gz')))
    return paires


def ecrire(src: Path, dst: Path) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    # mtime=0 : la sortie ne dépend que du contenu, donc pas de diff inutile.
    dst.write_bytes(gzip.compress(src.read_bytes(), compresslevel=9, mtime=0))


def main() -> int:
    verifier = '--verifier' in sys.argv[1:]
    paires = sources()
    if not paires:
        print('Aucun cours .tdc trouvé dans assets/courses/', file=sys.stderr)
        return 1

    attendus = {dst for _, dst in paires}
    ecarts = []
    for src, dst in paires:
        if verifier:
            if not dst.exists():
                ecarts.append(f'manquant : {dst.relative_to(ROOT)}')
            elif gzip.decompress(dst.read_bytes()) != src.read_bytes():
                ecarts.append(f'périmé : {dst.relative_to(ROOT)}')
        else:
            ecrire(src, dst)

    for orphelin in sorted(CIBLE.rglob('*.tdc.gz')):
        if orphelin not in attendus:
            if verifier:
                ecarts.append(f'sans source : {orphelin.relative_to(ROOT)}')
            else:
                orphelin.unlink()

    if verifier:
        if ecarts:
            print('\n'.join(ecarts), file=sys.stderr)
            print('Lancer : python3 scripts/compresser_cours.py', file=sys.stderr)
            return 1
        print(f'{len(paires)} cours compressés à jour')
        return 0

    print(f'{len(paires)} cours compressés dans {CIBLE.relative_to(ROOT)}')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
