# Cartographie OWASP MASVS : T2DECODE

Ce document met en correspondance les contrôles de sécurité de T2DECODE avec l'OWASP MASVS (Mobile Application Security Verification Standard). Il s'agit d'une auto-évaluation, sans audit externe.

Éditeur : Association TUTODECODE (Loi 1901, SIREN 102 763 133).  
Licence : **GNU General Public License v3.0 (GPLv3)**.

---

## Modèle de menace

T2DECODE est une application pédagogique qui fonctionne hors ligne. Les risques principaux identifiés sont :

1. Repackaging : modification non autorisée des binaires (APK, DMG, paquets) par des tiers qui réutilisent la marque de l'association.
2. Chaîne d'approvisionnement : paquets malveillants ou typosquatting sur les registres de dépendances.
3. Falsification des attestations : altération du manifeste d'intégrité des cours et des ressources.

---

## Correspondance avec les exigences MASVS

| Exigence MASVS | Domaine | Implémentation T2DECODE | Statut déclaré |
| :--- | :--- | :--- | :---: |
| MASVS-STORAGE | Stockage des données locales | `StorageService` (SharedPreferences), pas de clé secrète stockée en clair, aucune donnée transmise à un service cloud. | Déclaré conforme |
| MASVS-CRYPTO | Cryptographie | SHA-256 pour la validation des empreintes d'assets, chiffrement pour les échanges LAN Ghost Link. | Déclaré conforme |
| MASVS-AUTH | Authentification et accès local | Mode local sans identifiant externe. Déverrouillage pédagogique des modules par questionnaire. | Déclaré conforme |
| MASVS-NETWORK | Communications réseau | Fonctionnement hors ligne possible. Toutes les requêtes passent par `lib/core/security/network_policy.dart` (modes Hors ligne et Zéro réseau), vérifié par `test/unit/egress_guard_test.dart`. Ghost AI vise localhost ou le réseau local. | Déclaré conforme |
| MASVS-PLATFORM | Interaction avec la plateforme | Permissions Android, Linux et macOS limitées au nécessaire ; contrôle des permissions dangereuses dans la CI. | Déclaré conforme |
| MASVS-CODE | Qualité du code, dépendances, build | `Gitleaks`, `Semgrep SAST`, `Google OSV-Scanner`, `Trivy`, `Yamllint`, `ShellCheck`, `flutter analyze`, `verify_checksums.py`. | Déclaré conforme |
| MASVS-RESILIENCE | Intégrité et résistance à l'altération | `AssetIntegrityService`, `BuildVerification`, `AntiTampering`, `IdentityVerification`, `SourceAuthentication`, `PlagiarismProtection`. | Déclaré conforme |

---

## Outils associés

* Analyse statique et secrets : `Semgrep`, `Trivy`, `Gitleaks`.
* Vérification à l'exécution : `AssetIntegrityService`, appelé depuis l'écran d'accueil (`lib/features/home/screens/home_screen.dart`).
* Dépendances : `osv-scanner` et contrôle HTTPS de `pubspec.lock`.
