// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2026 TUTODECODE Association <contact@tutodecode.org>
//
// Page transition (slide + fade), staggered list entrance and
// loading skeletons. All respect reduced motion.

import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Slide + fade page route, [TdcMotion.slow] with [TdcMotion.curve].
class TdcPageRoute<T> extends PageRouteBuilder<T> {
  TdcPageRoute({required WidgetBuilder builder, super.settings})
      : super(
          transitionDuration: TdcMotion.slow,
          reverseTransitionDuration: TdcMotion.base,
          pageBuilder: (context, _, __) => builder(context),
          transitionsBuilder: (context, animation, _, child) =>
              TdcSlideFade(animation: animation, child: child),
        );
}

/// Theme-level builder so `MaterialPageRoute` gets the same motion.
class TdcPageTransitionsBuilder extends PageTransitionsBuilder {
  const TdcPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) =>
      TdcSlideFade(animation: animation, child: child);
}

class TdcSlideFade extends StatelessWidget {
  final Animation<double> animation;
  final Widget child;

  const TdcSlideFade({super.key, required this.animation, required this.child});

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return child;
    final t = CurvedAnimation(
      parent: animation,
      curve: TdcMotion.curve,
      reverseCurve: TdcMotion.curve.flipped,
    );
    return FadeTransition(
      opacity: t,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, TdcMotion.slideOffset),
          end: Offset.zero,
        ).animate(t),
        child: child,
      ),
    );
  }
}

/// Fades and slides a list item in, delayed by `index * stagger`.
/// Only the first [maxStaggered] items wait, so long lists stay fast.
class TdcStaggered extends StatefulWidget {
  final int index;
  final Widget child;
  final int maxStaggered;

  const TdcStaggered({
    super.key,
    required this.index,
    required this.child,
    this.maxStaggered = 8,
  });

  @override
  State<TdcStaggered> createState() => _TdcStaggeredState();
}

class _TdcStaggeredState extends State<TdcStaggered>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: TdcMotion.base,
  );
  bool _started = false;
  Timer? _delay;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _c.value = 1;
      return;
    }
    final slot = widget.index.clamp(0, widget.maxStaggered);
    _delay = Timer(TdcMotion.stagger * slot, _c.forward);
  }

  @override
  void dispose() {
    _delay?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      TdcSlideFade(animation: _c, child: widget.child);
}

/// Placeholder block shown while content loads (instead of a spinner).
class TdcSkeleton extends StatefulWidget {
  final double? width;
  final double height;

  const TdcSkeleton({super.key, this.width, this.height = TdcSpacing.md});

  /// A few text-like lines, last one shorter.
  static Widget lines({int count = 3}) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < count; i++) ...[
            FractionallySizedBox(
              widthFactor: i == count - 1 ? 0.6 : 1,
              child: const TdcSkeleton(height: TdcSpacing.ms),
            ),
            if (i < count - 1) const SizedBox(height: TdcSpacing.sm),
          ],
        ],
      );

  @override
  State<TdcSkeleton> createState() => _TdcSkeletonState();
}

class _TdcSkeletonState extends State<TdcSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _pulse.stop();
      _pulse.value = 0.5;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Chargement',
      child: FadeTransition(
        opacity: Tween(begin: 0.5, end: 1.0).animate(_pulse),
        child: Container(
          width: widget.width,
          height: widget.height,
          color: TdcColors.surfaceHover,
        ),
      ),
    );
  }
}
