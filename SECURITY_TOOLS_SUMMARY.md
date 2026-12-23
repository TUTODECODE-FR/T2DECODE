# T2DECODE : outils de sécurité

Ce document liste les outils d'analyse et les contrôles utilisés dans l'intégration continue (GitHub Actions, `.gitlab-ci.yml`) et dans le code. Les définitions font foi : voir `.github/workflows/` et `.gitlab-ci.yml`. Certains jobs GitLab sont en `allow_failure` ou ignorent leur code de retour (`|| true`) : ils signalent sans bloquer.

## Analyse statique

- Semgrep : code Dart, Python et Shell.
- Contrôle des fonctions C/C++ à risque (`strcpy`, `gets`, `sprintf`) dans le code natif.
- Détection des caractères Unicode bidirectionnels invisibles (« Trojan Source », CVE-2021-42574).

## Secrets

- Gitleaks : historique et code source (clés d'API, jetons, clés privées).
- Contrôle par motifs dans la CI de dépôt (`ci.yml`, `.gitlab-ci.yml`).

## Dépendances et chaîne d'approvisionnement

- OSV-Scanner : `pubspec.lock` comparé aux bases de vulnérabilités connues.
- Trivy : système de fichiers et images Docker.
- Contrôle qu'aucune dépendance de `pubspec.lock` n'est récupérée en HTTP.

## Conteneurs

- Hadolint : lint des `Dockerfile`.

## Binaires

- Android : réduction du code et des ressources (R8, `isMinifyEnabled` et `isShrinkResources`).
- Dart : compilation avec `--obfuscate --split-debug-info=build/debug-info` (voir le `Makefile`).

## Android

- MobSF : analyse des APK (configuration réseau, permissions, fuites dans les fichiers SQLite et Dex), workflow `mobsf.yml`.

## Antivirus et intégrité

- ClamAV : analyse du code et des fichiers produits.
- `AssetIntegrityService` : vérification des empreintes SHA-256 des assets (`assets/asset_checksums.json`) dans l'application.

## Commits

- DCO : chaque commit porte une ligne `Signed-off-by`. Les clés GPG ou SSH de signature sont recommandées.
