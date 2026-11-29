#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Contrôle des défauts d'affichage de T2DECODE avant une version.

Lance test/affichage/debordements_test.dart (chaque écran à 8 tailles de
fenêtre) pour une ou plusieurs plateformes simulées, puis écrit un rapport
(écran, taille, erreur). Sortie 0 = aucun défaut, 1 = défauts, 2 = erreur.

    python3 scripts/test-affichage.py                  # hôte + android
    python3 scripts/test-affichage.py --toutes         # android, ios, macos, linux, windows
    python3 scripts/test-affichage.py -p windows linux
    python3 scripts/test-affichage.py --ci             # GitHub Actions : hôte seulement

Les tests de widgets tournent sur l'hôte en simulant la plateforme
(TargetPlatform) : mise en page, barres de défilement et comportements propres
à chaque OS. Les vrais OS sont couverts par la matrice GitHub Actions
(job « affichage » de .github/workflows/release.yml). Le script indique aussi
les émulateurs et VM présents sur la machine (Android, UTM, Parallels, Docker).
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import platform
import re
import shutil
import subprocess
import sys
from pathlib import Path

RACINE = Path(__file__).resolve().parent.parent
TEST = "test/affichage/debordements_test.dart"
PLATEFORMES = ["android", "iOS", "macOS", "linux", "windows"]


def flutter() -> str:
    if os.environ.get("FLUTTER"):
        return os.environ["FLUTTER"]
    for p in (Path.home() / ".flutter-3.44.1/bin/flutter", RACINE / ".flutter-sdk/bin/flutter"):
        if p.exists():
            return str(p)
    trouve = shutil.which("flutter")
    if not trouve:
        sys.exit("❌ Flutter introuvable (variable FLUTTER ou PATH)")
    return trouve


def plateforme_hote() -> str:
    s = platform.system()
    return {"Darwin": "macOS", "Windows": "windows"}.get(s, "linux")


def lancer(fl: str, plateforme: str) -> dict:
    """Lance le test pour une plateforme simulée et lit les lignes DEFAUT_AFFICHAGE."""
    cmd = [fl, "test", "--no-pub", TEST, "-r", "expanded",
           f"--dart-define=PLATEFORME={plateforme}", "--dart-define=SKIP_GOLDENS=true"]
    print(f"▶ {plateforme} …", flush=True)
    debut = dt.datetime.now()
    proc = subprocess.run(cmd, cwd=RACINE, capture_output=True, text=True,
                          encoding="utf-8", errors="replace")
    sortie = proc.stdout + proc.stderr
    defauts, ecrans = [], 0
    for ligne in sortie.splitlines():
        champs = ligne.rstrip("\r").split("\t")
        if champs[0] == "DEFAUT_AFFICHAGE" and len(champs) >= 5:
            defauts.append({"route": champs[2], "taille": champs[3], "erreur": champs[4]})
        elif champs[0] == "ECRANS_TESTES" and len(champs) >= 3:
            ecrans = int(champs[2])
    if proc.returncode == 0:
        etat = "OK"
    elif defauts:
        etat = "DEFAUTS"
    else:
        etat = "ERREUR"
    duree = (dt.datetime.now() - debut).seconds
    print(f"  {etat} : {ecrans} écrans, {len(defauts)} défaut(s), {duree} s", flush=True)
    res = {"plateforme": plateforme, "etat": etat, "ecrans": ecrans,
           "defauts": defauts, "duree_s": duree}
    if etat == "ERREUR":
        res["journal"] = "\n".join(sortie.splitlines()[-40:])
    return res


def environnement() -> list[str]:
    """Émulateurs et VM présents (rien n'est installé ni démarré)."""
    notes = []

    def cmd(*a: str) -> str:
        try:
            return subprocess.run(a, capture_output=True, text=True, timeout=20).stdout
        except (OSError, subprocess.TimeoutExpired):
            return ""

    sdk = os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT") \
        or str(Path.home() / "Library/Android/sdk")
    emu = Path(sdk) / "emulator/emulator"
    avds = cmd(str(emu), "-list-avds").split() if emu.exists() else []
    if avds:
        notes.append(f"Émulateur Android : {', '.join(avds)} (lancement réel : "
                     "`flutter run -d <avd>` ; non automatisé)")
    else:
        notes.append("Émulateur Android : absent (ni paquet emulator ni AVD dans le SDK) "
                     "→ couvert par la simulation android")
    if shutil.which("utmctl"):
        vms = [l.split(None, 2)[2] for l in cmd("utmctl", "list").splitlines()[1:]
               if len(l.split(None, 2)) == 3]
        notes.append(f"UTM : VM {', '.join(vms) or 'aucune'} — aucune VM de test Linux/Windows "
                     "avec Flutter identifiée → couvert par la matrice GitHub Actions")
    if shutil.which("prlctl"):
        notes.append("Parallels : présent (non utilisé)")
    if shutil.which("docker"):
        images = cmd("docker", "images", "--format", "{{.Repository}}:{{.Tag}}")
        flutter_img = [i for i in images.split() if "flutter" in i]
        notes.append("Docker : " + (f"image Flutter locale {flutter_img[0]}"
                                    if flutter_img else "aucune image Flutter locale "
                                    "(non téléchargée : plusieurs Go)"))
    return notes


def rapport_md(resultats: list[dict], notes: list[str]) -> str:
    l = [f"# Rapport d'affichage T2DECODE — {dt.datetime.now():%Y-%m-%d %H:%M}", ""]
    total = sum(len(r["defauts"]) for r in resultats)
    l.append(f"Hôte : {plateforme_hote()} — {'✅ aucun défaut' if total == 0 and all(r['etat'] == 'OK' for r in resultats) else f'❌ {total} défaut(s)'}")
    l += ["", "| Plateforme simulée | État | Écrans × tailles | Défauts | Durée |",
          "|---|---|---|---|---|"]
    for r in resultats:
        l.append(f"| {r['plateforme']} | {r['etat']} | {r['ecrans']} | {len(r['defauts'])} | {r['duree_s']} s |")
    # regroupement : même erreur au même endroit sur plusieurs tailles/plateformes
    groupes: dict[tuple, dict] = {}
    for r in resultats:
        for d in r["defauts"]:
            cle = (d["route"], re.sub(r"by [\d.]+ pixels", "by N pixels", d["erreur"]))
            g = groupes.setdefault(cle, {"tailles": set(), "plateformes": set(), "exemple": d["erreur"]})
            g["tailles"].add(d["taille"].split()[0])
            g["plateformes"].add(r["plateforme"])
    if groupes:
        l += ["", "## Défauts", "", "| Écran | Erreur | Tailles | Plateformes |", "|---|---|---|---|"]
        for (route, _), g in sorted(groupes.items()):
            err = g["exemple"].replace("|", "\\|")
            l.append(f"| `{route}` | {err} | {', '.join(sorted(g['tailles']))} | {', '.join(sorted(g['plateformes']))} |")
    for r in resultats:
        if r["etat"] == "ERREUR":
            l += ["", f"## Erreur d'exécution ({r['plateforme']})", "", "```", r["journal"], "```"]
    l += ["", "## Environnement", ""] + [f"- {n}" for n in notes]
    l += ["", "Tailles : téléphone 320×568 et 390×844, téléphone paysage 844×390, tablette 768×1024 "
          "et 1024×768, bureau réduit 800×500, bureau 1280×720 et 1920×1080."]
    return "\n".join(l) + "\n"


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("-p", "--plateformes", nargs="+", choices=PLATEFORMES)
    ap.add_argument("--toutes", action="store_true", help="les 5 plateformes")
    ap.add_argument("--ci", action="store_true", help="hôte seulement, sans inventaire")
    ap.add_argument("--rapport", default="build/affichage/rapport.md")
    a = ap.parse_args()

    if a.toutes:
        cibles = PLATEFORMES
    elif a.plateformes:
        cibles = a.plateformes
    elif a.ci:
        cibles = [plateforme_hote()]
    else:
        cibles = [plateforme_hote(), "android"]

    fl = flutter()
    resultats = [lancer(fl, p) for p in cibles]
    notes = [] if a.ci else environnement()

    sortie = RACINE / a.rapport
    sortie.parent.mkdir(parents=True, exist_ok=True)
    sortie.write_text(rapport_md(resultats, notes), encoding="utf-8")
    sortie.with_suffix(".json").write_text(
        json.dumps(resultats, ensure_ascii=False, indent=1), encoding="utf-8")
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as f:
            f.write(rapport_md(resultats, notes))
    print(f"Rapport : {sortie}")

    if any(r["etat"] == "ERREUR" for r in resultats):
        print("❌ le contrôle d'affichage n'a pas pu tourner")
        return 2
    n = sum(len(r["defauts"]) for r in resultats)
    if n:
        print(f"❌ {n} défaut(s) d'affichage : version refusée")
        return 1
    print("✅ affichage OK à toutes les tailles")
    return 0


if __name__ == "__main__":
    sys.exit(main())
