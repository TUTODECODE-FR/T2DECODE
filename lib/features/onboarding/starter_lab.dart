// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026-2027 TUTODECODE Association <contact@tutodecode.org>
//
// First-run : au tout premier lancement, l'utilisateur ne tombe pas sur un
// accueil à choix multiples. Il entre direct dans un lab starter de moins
// d'une minute — trois vraies commandes dans un terminal réel — pour un
// premier succès concret (la « loi des premières secondes »). Le lab terminé,
// on marque le first-run vu et l'accueil s'affiche, série jour 1 déjà lancée.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tutodecode/core/theme/app_theme.dart';
import 'package:tutodecode/features/courses/data/course_lab.dart';
import 'package:tutodecode/features/courses/providers/courses_provider.dart';
import 'package:tutodecode/features/courses/screens/course_lab_screen.dart';
import 'package:tutodecode/features/home/screens/home_screen.dart';

/// Lab d'accueil : trois commandes réelles, vérifiées sur le terminal virtuel.
const CourseLab kStarterLab = CourseLab(
  id: 'starter-premiers-pas',
  title: 'Premiers pas',
  scenario: '''
# Bienvenue dans T2DECODE

Pas de cours à lire pour commencer : tu vas **faire**.

Un vrai terminal t'attend ci-dessous. Trois commandes, moins d'une minute,
et tu auras déjà manipulé un système — exactement ce que font les pros.

Tape les commandes une par une. Chaque étape se coche toute seule.''',
  files: [
    LabFile('/home/admin/bienvenue.txt',
        'Bien joué. Tu viens de lister tes fichiers.\n', 420),
  ],
  steps: [
    LabStep(
      task: 'Qui es-tu sur cette machine ? Tape  whoami',
      hint: 'Écris simplement : whoami',
      checks: [LabCheck('ran', 'whoami')],
    ),
    LabStep(
      task: 'Liste ce qu\'il y a ici. Tape  ls',
      hint: 'Écris simplement : ls',
      checks: [LabCheck('ran', 'ls')],
    ),
    LabStep(
      task: 'Où te trouves-tu dans l\'arborescence ? Tape  pwd',
      hint: 'Écris simplement : pwd',
      checks: [LabCheck('ran', 'pwd')],
    ),
  ],
  debrief: '''
# C'est fait — tu l'as **fait**, pas seulement lu.

Trois commandes, une vraie machine sous les doigts. Ta **série jour 1** est
lancée. On enchaîne sur ton premier parcours : tu gardes l'élan.''',
);

/// Porte d'entrée de l'app : décide, une fois l'état chargé, entre splash,
/// first-run et accueil. Évite tout écran vide au démarrage.
class StartupGate extends StatelessWidget {
  const StartupGate({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<CoursesProvider>(
      builder: (context, courses, _) {
        if (!courses.loaded) return const _StartupSplash();
        if (courses.needsOnboarding) {
          return CourseLabScreen(
            lab: kStarterLab,
            finishCta: 'Commencer mon parcours',
            onFinished: () =>
                context.read<CoursesProvider>().completeOnboarding(),
          );
        }
        return const HomeScreen();
      },
    );
  }
}

class _StartupSplash extends StatelessWidget {
  const _StartupSplash();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: TdcColors.bg,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'T2DECODE',
              style: TextStyle(
                fontFamily: 'Aileron',
                color: TdcColors.accent,
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: 2,
              ),
            ),
            SizedBox(height: 18),
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: TdcColors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
