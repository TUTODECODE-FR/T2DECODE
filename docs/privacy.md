# Confidentialité

T2DECODE fonctionne sans cloud et hors ligne, sans télémétrie.
L’application ne transfère aucune donnée personnelle vers Internet ou un serveur tiers.

## Engagements
- Aucune télémétrie ni analytics : pas de tracking publicitaire, pas de profilage.
- Aucune dépendance à Firebase, Sentry ou Mixpanel.
- Aucune API distante obligatoire pour utiliser l’app.
- Fonctionnement hors ligne possible (cours, outils, labs, préférences).
- IA optionnelle : l’IA locale via Ollama n’est jamais un prérequis.

## Ce que T2DECODE ne fait pas

- Pas de compte obligatoire.
- Pas d’identifiant publicitaire.
- Pas de collecte d’événements d’usage.
- Pas de monétisation ni revente de données.

## Données traitées et stockage

T2DECODE stocke principalement des données **fonctionnelles locales** :
- préférences (thème, options, configuration)
- progression et états de lecture
- configuration réseau locale (ex : URL Ollama si l’utilisateur l’active)

Ces données sont stockées localement sur l’appareil (ex : `SharedPreferences` selon la plateforme).

## Réseau : quand et pourquoi ?

T2DECODE peut effectuer des communications réseau dans les cas suivants :

1) **Ollama (IA locale)**  
- connexion à `localhost` ou à une adresse du réseau local (LAN) **configurée par l’utilisateur**
- but : générer des réponses IA **localement**, sans cloud

2) **Ghost Link (LAN)**  
- communication sur le réseau local (LAN) pour découverte/échange entre appareils

3) T2C Phantom (optionnel)
- si le réglage « Cours T2C Phantom » est activé, récupération de cours via `cours.t2c`, servi par T2C Phantom sur l’ordinateur

4) Vérification de la version officielle (à la demande)
- depuis l’écran de vérification de la build, une requête vers l’API publique de GitHub compare la version installée à la version officielle, uniquement quand l’utilisateur la lance

5) NetKit (à la demande)
- sondes réseau et requêtes DNS vers les destinations saisies par l’utilisateur

En dehors de ces usages, l’application n’a pas besoin d’Internet : pas de tracking, pas de service externe imposé.

## Contrôle utilisateur

T2DECODE inclut des réglages pour limiter/désactiver le réseau (ex : “mode zéro réseau”).
Quand le réseau est désactivé, les fonctionnalités concernées doivent rester **non bloquantes**.

## Permissions système

Selon les fonctionnalités utilisées, l’application peut demander :
- réseau local (Ghost Link / connexion LAN)
- photothèque (si vous choisissez d’importer/exporter des images)

Les permissions sont utilisées uniquement pour la fonctionnalité demandée.

## Sauvegardes (OS)

Selon votre plateforme et vos réglages système, les données locales peuvent être incluses dans des mécanismes de sauvegarde gérés par l’OS (ex : sauvegarde appareil).
T2DECODE n’envoie pas ces données : elles restent sous le contrôle de votre système.

## Sécurité

L’application embarque des mécanismes locaux (sans cloud) de :
- vérification d’intégrité des assets
- protections anti‑altération et écrans de vérification

## Conservation / suppression

Les données restent sur votre appareil jusqu’à suppression manuelle :
- suppression via les réglages (si proposé)
- ou suppression de l’application (désinstallation)

## Contact

- Support : https://github.com/TUTODECODE-FR/T2DECODE/issues
