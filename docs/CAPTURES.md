# Captures d'écran de T2DECODE

Ce que contient l'application, écran par écran. Les images sont produites par
l'application elle-même (rendu Flutter, polices de l'app), pas retouchées.

Pour les régénérer après une modification :

```bash
make screenshots
```

Les tests `test/screenshots/` affichent chaque écran, vérifient qu'il se construit
sans erreur, puis écrivent les images dans `docs/images/screenshots/`.

## Accueil

Point d'entrée : progression, parcours et accès à tous les modules depuis la barre latérale.

<img src="images/screenshots/app-accueil.png" width="820" alt="Écran d'accueil">

## Outils

40 utilitaires hors ligne (sous-réseaux, ports, DNS, hachage, mots de passe…) et 15 simulateurs, classés par catégorie.

<img src="images/screenshots/app-outils.png" width="820" alt="Boîte à outils">

## Cheat Sheets

116 commandes classées par thème (Red Team, Blue Team, Linux, Windows, Docker…). Les commandes sensibles sont signalées.

<img src="images/screenshots/app-cheat-sheets.png" width="820" alt="Cheat sheets">

## T2C Lab

Simulateurs interactifs : terminal Linux, sous-réseaux, routage, trames, droits, binaire, réseau, sécurité, préparation CTF… Données synthétiques, aucun scan réel.

<img src="images/screenshots/app-lab.png" width="820" alt="Lab interactif">

## Roadmap

Parcours par profil (Débutant, Red Team, Blue Team, Sysadmin & DevOps) avec compétences visées et modules à suivre.

<img src="images/screenshots/app-roadmap.png" width="820" alt="Roadmap">

## Ghost AI

Tuteur local optionnel via [Ollama](https://ollama.com). Sans Ollama (cas de la capture), l'application reste entièrement utilisable.

<img src="images/screenshots/app-chat-ia.png" width="820" alt="Ghost AI">

## Ghost Link

Messagerie chiffrée pair à pair sur le réseau local, sans serveur.

<img src="images/screenshots/app-ghost-link.png" width="820" alt="Ghost Link arrêté">

### Partager un salon entre deux appareils

Deux appareils ne se comprennent que s'ils ont le même mot de passe de salon (c'est la clé de chiffrement).
Bouton clé → le mot de passe s'affiche en QR et en texte. Sur l'autre appareil : scanner le QR avec
l'appareil photo, coller le texte dans « Rejoindre un salon », puis **Rejoindre**.

<img src="images/screenshots/ghost-link-salon.png" width="820" alt="Mot de passe du salon Ghost Link">

## Paramètres

Transparence réseau : mode zéro réseau, mode hors ligne global, mises à jour des cours, modules installés.

<img src="images/screenshots/app-parametres.png" width="820" alt="Paramètres">
