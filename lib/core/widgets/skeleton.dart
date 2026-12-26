// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

/// Bloc gris anime affiche a la place d'un contenu qui charge.
///
/// Evite les zones vides : l'utilisateur voit tout de suite la forme de ce qui
/// arrive, comme sur les grandes plateformes video.
class Skeleton extends StatelessWidget {
  const Skeleton({
    super.key,
    this.width,
    this.height = 16,
    this.borderRadius = 8,
    this.shape = BoxShape.rectangle,
  });

  /// Carre aux coins arrondis, a la taille d'une icone d'application.
  const Skeleton.icon({super.key, double size = 72})
      : width = size,
        height = size,
        borderRadius = 18,
        shape = BoxShape.rectangle;

  /// Ligne de texte.
  const Skeleton.line({super.key, this.width, this.height = 12})
      : borderRadius = 6,
        shape = BoxShape.rectangle;

  final double? width;
  final double height;
  final double borderRadius;
  final BoxShape shape;

  @override
  Widget build(BuildContext context) {
    final bool sombre = Theme.of(context).brightness == Brightness.dark;
    final Color fond = sombre ? Colors.white10 : Colors.black12;
    final Color reflet = sombre ? Colors.white24 : Colors.black26;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: fond,
        shape: shape,
        borderRadius: shape == BoxShape.circle
            ? null
            : BorderRadius.circular(borderRadius),
      ),
    )
        .animate(onPlay: (AnimationController c) => c.repeat())
        .shimmer(duration: 1200.ms, color: reflet);
  }
}

/// Liste de cartes en cours de chargement : un titre et deux lignes par carte.
class SkeletonList extends StatelessWidget {
  const SkeletonList({
    super.key,
    this.count = 4,
    this.lines = 2,
    this.padding = const EdgeInsets.only(top: 12),
  });

  final int count;
  final int lines;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: List<Widget>.generate(
        count,
        (int i) => Padding(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Skeleton.line(width: 180, height: 16),
              for (int l = 0; l < lines; l++) ...<Widget>[
                const SizedBox(height: 8),
                Skeleton.line(width: l.isEven ? 280 : 220),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Grille de squelettes, pour une liste de vignettes en cours de chargement.
class SkeletonGrid extends StatelessWidget {
  const SkeletonGrid({
    super.key,
    this.count = 6,
    this.itemSize = 72,
    this.spacing = 16,
    this.withLabel = true,
  });

  final int count;
  final double itemSize;
  final double spacing;
  final bool withLabel;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: spacing,
      runSpacing: spacing,
      children: List<Widget>.generate(
        count,
        (int i) => Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Skeleton.icon(size: itemSize),
            if (withLabel) ...<Widget>[
              const SizedBox(height: 8),
              Skeleton.line(width: itemSize * 0.8),
            ],
          ],
        ),
      ),
    );
  }
}
