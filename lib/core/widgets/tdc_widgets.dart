// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
// ============================================================
// tdc_widgets.dart — Composants UI réutilisables TutoDeCode
// Hover, animations, motion
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../theme/app_theme.dart';
import 'tdc_mascot.dart';
import 'tdc_motion.dart';
import 'tdc_states.dart';

// ─────────────────────────────────────────────────────────────
// TdcCard — Carte avec hover, scale au clic, ombre dynamique
// ─────────────────────────────────────────────────────────────
class TdcCard extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? padding;
  final bool showHoverBorder;
  final double borderRadius;

  const TdcCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding,
    this.showHoverBorder = true,
    this.borderRadius = 0,
  });

  @override
  State<TdcCard> createState() => _TdcCardState();
}

class _TdcCardState extends State<TdcCard> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : MouseCursor.defer,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _pressed ? 0.985 : 1.0,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOutCubic,
          child: AnimatedSlide(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            offset: Offset(0, _hovered && widget.onTap != null ? -0.02 : 0),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              padding: widget.padding ?? const EdgeInsets.all(TdcSpacing.lg),
              decoration: BoxDecoration(
                color: _hovered && widget.onTap != null
                    ? TdcColors.surfaceAlt
                    : TdcColors.bg,
                borderRadius: BorderRadius.all(
                  Radius.circular(widget.borderRadius),
                ),
                border: Border.all(
                  color:
                      _hovered && widget.showHoverBorder && widget.onTap != null
                      ? TdcColors.borderAccent
                      : TdcColors.border,
                  width: 1,
                ),
                boxShadow: const [],
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// TdcSectionTitle — Titre de section avec pastille animée
// ─────────────────────────────────────────────────────────────
class TdcSectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  final double? fontSize;

  const TdcSectionTitle(this.text, {super.key, this.trailing, this.fontSize});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            text.toUpperCase(),
            style: TextStyle(
              color: TdcColors.textMuted,
              fontWeight: FontWeight.w700,
              fontSize: fontSize ?? 11,
              letterSpacing: 2.6,
            ),
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────
// TdcStatusBadge — Badge de statut coloré
// ─────────────────────────────────────────────────────────────
class TdcStatusBadge extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;

  const TdcStatusBadge({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: TdcRadius.sm,
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 10, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// TdcInfoRow — Ligne label/valeur uniformisée
// ─────────────────────────────────────────────────────────────
class TdcInfoRow extends StatelessWidget {
  final String label;
  final String value;
  final IconData? icon;
  final bool copyable;

  const TdcInfoRow({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.copyable = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16, color: TdcColors.textMuted),
            const SizedBox(width: 10),
          ],
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: const TextStyle(color: TdcColors.textMuted, fontSize: 13),
            ),
          ),
          Flexible(
            flex: 3,
            child: MouseRegion(
              cursor: copyable ? SystemMouseCursors.click : MouseCursor.defer,
              child: GestureDetector(
                onTap: copyable ? () {} : null,
                child: Text(
                  value,
                  style: const TextStyle(
                    color: TdcColors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    fontFamily: 'monospace',
                  ),
                  textAlign: TextAlign.right,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// TdcFadeSlide — Entrée fade + slide + léger scale
// ─────────────────────────────────────────────────────────────
class TdcFadeSlide extends StatelessWidget {
  final Widget child;
  final Duration delay;
  final double offsetY;

  const TdcFadeSlide({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.offsetY = 20,
  });

  @override
  Widget build(BuildContext context) {
    return child
        .animate(delay: delay)
        .fadeIn(duration: 380.ms, curve: Curves.easeOutCubic)
        .slideY(
          begin: offsetY / 100,
          end: 0,
          duration: 380.ms,
          curve: Curves.easeOutCubic,
        )
        .scale(
          begin: const Offset(0.96, 0.96),
          duration: 400.ms,
          curve: Curves.easeOutCubic,
        );
  }
}

// ─────────────────────────────────────────────────────────────
// TdcEmptyState — État vide standardisé
// ─────────────────────────────────────────────────────────────
class TdcEmptyState extends StatelessWidget {
  final IconData? icon;
  final String title;
  final String? subtitle;
  final Widget? action;

  /// When set, shows the mascot instead of [icon].
  final TdcMascotPose? pose;

  /// Clickable next steps (e.g. search suggestions).
  final List<TdcSuggestion> suggestions;

  const TdcEmptyState({
    super.key,
    this.icon,
    required this.title,
    this.subtitle,
    this.action,
    this.pose,
    this.suggestions = const [],
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pose != null)
            TdcMascot(pose: pose!, size: 88)
          else if (icon != null)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(
                color: TdcColors.surfaceAlt,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 32, color: TdcColors.textMuted),
            ).tdcFloatY(amount: 4, period: 3500.ms),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: TdcColors.textSecondary,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            Text(
              subtitle!,
              style: const TextStyle(color: TdcColors.textMuted, fontSize: 13),
              textAlign: TextAlign.center,
            ),
          ],
          if (suggestions.isNotEmpty) ...[
            const SizedBox(height: TdcSpacing.md),
            TdcSuggestionChips(suggestions: suggestions),
          ],
          if (action != null) ...[const SizedBox(height: 20), action!],
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// TdcPageWrapper — Largeur max + fond animé
// ─────────────────────────────────────────────────────────────
class TdcPageWrapper extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  final EdgeInsetsGeometry? padding;

  const TdcPageWrapper({
    super.key,
    required this.child,
    this.maxWidth = kDesktopContentMaxWidth,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    return TdcAnimatedPageScrim(
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Padding(
            padding: padding ?? const EdgeInsets.all(TdcSpacing.xl),
            child: child,
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// TdcKeyboardShortcut — Tag raccourci clavier
// ─────────────────────────────────────────────────────────────
class TdcKeyboardShortcut extends StatelessWidget {
  final String keys;
  const TdcKeyboardShortcut(this.keys, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: TdcColors.surfaceAlt,
        borderRadius: TdcRadius.sm,
        border: Border.all(color: TdcColors.border),
      ),
      child: Text(
        keys,
        style: const TextStyle(
          color: TdcColors.textMuted,
          fontSize: 10,
          fontFamily: 'monospace',
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// TdcToolHeader — En-tête standardisé pour les outils
// ─────────────────────────────────────────────────────────────
class TdcToolHeader extends StatelessWidget {
  final String title;
  final String description;
  final String howToUse;

  const TdcToolHeader({
    super.key,
    required this.title,
    required this.description,
    required this.howToUse,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 24),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: TdcColors.surface,
        borderRadius: TdcRadius.lg,
        border: Border.all(color: TdcColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.info_outline, color: TdcColors.accent, size: 24),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: TdcColors.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            description,
            style: const TextStyle(
              color: TdcColors.textSecondary,
              fontSize: 14,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 24),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: TdcColors.bg,
              borderRadius: TdcRadius.md,
              border: Border.all(
                color: TdcColors.border.withValues(alpha: 0.5),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'COMMENT ÇA FONCTIONNE ?',
                  style: TextStyle(
                    color: TdcColors.textMuted,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  howToUse,
                  style: const TextStyle(
                    color: TdcColors.textSecondary,
                    fontSize: 13,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
