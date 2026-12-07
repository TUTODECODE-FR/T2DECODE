// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2026 TUTODECODE Association <contact@tutodecode.org>
//
// The TUTODECODE mascot: the TDC logo come to life. Same hexagon, same six
// nodes (hollow / solid as in TDC.svg), same stroke weights; the face takes
// the place of the "TDC" letters and uses their square stroke.
// Drawn in code on the logo's 500-unit grid, no asset.
// Used for empty states, search, P2P network state, offline mode and success.

import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

enum TdcMascotPose {
  /// Calm, blinks now and then (empty screens).
  idle,

  /// Eyes to the side, a beam sweeps the hexagon (search).
  scan,

  /// Upper nodes linked to two peers (P2P network).
  network,

  /// Dashed hexagon, eyes closed, muted (offline mode).
  offline,

  /// One eye squints, info-blue tone, never red (recoverable error).
  error,

  /// Square smiling eyes, every node lit (success, progress).
  happy,
}

class TdcMascot extends StatefulWidget {
  final TdcMascotPose pose;
  final double size;

  const TdcMascot({super.key, this.pose = TdcMascotPose.idle, this.size = 96});

  @override
  State<TdcMascot> createState() => _TdcMascotState();
}

class _TdcMascotState extends State<TdcMascot> with TickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this);

  /// Entrance of a pose: nodes light up one after another (40 ms each).
  late final AnimationController _intro = AnimationController(
      vsync: this, duration: TdcMotion.stagger * 6 + TdcMotion.fast);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant TdcMascot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pose != widget.pose) _sync();
  }

  void _sync() {
    _c.stop();
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduced) {
      _c.value = widget.pose == TdcMascotPose.scan ? 0.5 : 0;
      _intro.value = 1;
      return;
    }
    _intro.forward(from: 0);
    switch (widget.pose) {
      case TdcMascotPose.scan:
        _c.duration = const Duration(milliseconds: 1600);
        _c.repeat(reverse: true);
        break;
      case TdcMascotPose.idle:
      case TdcMascotPose.network:
      case TdcMascotPose.happy:
        // A blink near the end of every 4 s cycle.
        _c.duration = const Duration(seconds: 4);
        _c.repeat();
        break;
      case TdcMascotPose.offline:
      case TdcMascotPose.error:
        _c.value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    _intro.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: 'Mascotte TUTODECODE',
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedSwitcher(
          duration: TdcMotion.of(context, TdcMotion.base),
          switchInCurve: TdcMotion.curve,
          transitionBuilder: (child, a) => FadeTransition(
            opacity: a,
            child: ScaleTransition(
                scale: Tween(begin: TdcMotion.pressScale, end: 1.0).animate(a),
                child: child),
          ),
          child: AnimatedBuilder(
            key: ValueKey(widget.pose),
            animation: Listenable.merge([_c, _intro]),
            builder: (_, __) {
              final t = _c.value;
              final scan = widget.pose == TdcMascotPose.scan;
              return CustomPaint(
                size: Size.square(widget.size),
                painter: TdcMascotPainter(
                  pose: widget.pose,
                  sweep: scan ? TdcMotion.curve.transform(t) : 0.5,
                  blink: !scan && t > 0.96,
                  lit: TdcMotion.curve.transform(_intro.value),
                  pulse: widget.pose == TdcMascotPose.network
                      ? (math.sin(t * 4 * math.pi) + 1) / 2
                      : 0,
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Painter on the 500-unit grid of TDC.svg. Exposed for tests.
class TdcMascotPainter extends CustomPainter {
  final TdcMascotPose pose;

  /// 0..1 position of the scan beam.
  final double sweep;

  /// Eyes closed for one moment of the idle cycle.
  final bool blink;

  /// 0..1 entrance progress: solid nodes light up in turn.
  final double lit;

  /// 0..1 pulse of the linked nodes (network pose).
  final double pulse;

  TdcMascotPainter({
    required this.pose,
    this.sweep = 0.5,
    this.blink = false,
    this.lit = 1,
    this.pulse = 0,
  });

  static const _hex = [
    Offset(250, 72),
    Offset(404, 161),
    Offset(404, 339),
    Offset(250, 428),
    Offset(96, 339),
    Offset(96, 161),
  ];

  /// Hollow / solid pattern of the official logo.
  static const _logoSolid = [false, true, false, true, false, true];

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 500;
    canvas.save();
    canvas.translate((size.width - 500 * s) / 2, (size.height - 500 * s) / 2);
    canvas.scale(s);

    final offline = pose == TdcMascotPose.offline;
    final line = offline ? TdcColors.textMuted : TdcColors.accent;
    final solid = List<bool>.of(_logoSolid);
    final colors = List<Color>.filled(6, line);
    switch (pose) {
      case TdcMascotPose.offline:
        solid.fillRange(0, 6, false);
        break;
      case TdcMascotPose.network:
        for (final i in [0, 1, 5]) {
          solid[i] = true;
          colors[i] = TdcColors.info;
        }
        break;
      case TdcMascotPose.error:
        solid[0] = true;
        colors[0] = TdcColors.info;
        break;
      case TdcMascotPose.happy:
        solid.fillRange(0, 6, true);
        break;
      case TdcMascotPose.idle:
      case TdcMascotPose.scan:
        break;
    }

    if (pose == TdcMascotPose.network) _peers(canvas);

    final hex = Path()..addPolygon(_hex, true);
    canvas.drawPath(hex, Paint()..color = TdcColors.surfaceAlt);
    final edge = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 16
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(offline ? _dashed(hex, 34, 26) : hex, edge);

    if (pose == TdcMascotPose.scan) {
      canvas.save();
      canvas.clipPath(hex);
      final x = 110 + 280 * sweep;
      canvas.drawRect(Rect.fromLTWH(x - 44, 60, 44, 380),
          Paint()..color = TdcColors.accent.withValues(alpha: 0.16));
      canvas.drawRect(Rect.fromLTWH(x - 4, 60, 6, 380),
          Paint()..color = TdcColors.accent.withValues(alpha: 0.6));
      canvas.restore();
    }

    _face(canvas);

    for (var i = 0; i < 6; i++) {
      // Clockwise from the top, each solid node fills in after the last.
      final on = solid[i] && lit * 6 > i;
      final grow = colors[i] == TdcColors.info ? 4 * pulse : 0.0;
      _node(canvas, _hex[i], on, colors[i], 22 + grow);
    }
    canvas.restore();
  }

  void _face(Canvas canvas) {
    final eye = Paint()..color = TdcColors.accent;
    void bar(double x, double y, double w, double h, [Paint? p]) =>
        canvas.drawRect(Rect.fromLTWH(x, y, w, h), p ?? eye);

    switch (pose) {
      case TdcMascotPose.idle:
      case TdcMascotPose.network:
        if (blink) {
          bar(184, 244, 40, 14);
          bar(276, 244, 40, 14);
        } else {
          bar(190, 208, 24, 80);
          bar(286, 208, 24, 80);
        }
        break;
      case TdcMascotPose.scan:
        bar(214, 208, 24, 80);
        bar(310, 208, 24, 80);
        break;
      case TdcMascotPose.offline:
        final muted = Paint()..color = TdcColors.textMuted;
        bar(172, 250, 60, 22, muted);
        bar(268, 250, 60, 22, muted);
        break;
      case TdcMascotPose.error:
        bar(190, 214, 24, 72);
        bar(268, 240, 64, 22);
        bar(216, 322, 68, 16, Paint()..color = TdcColors.info);
        break;
      case TdcMascotPose.happy:
        for (final x in [172.0, 268.0]) {
          canvas.drawPath(
            Path()
              ..moveTo(x, 290)
              ..lineTo(x, 224)
              ..lineTo(x + 60, 224)
              ..lineTo(x + 60, 290)
              ..lineTo(x + 38, 290)
              ..lineTo(x + 38, 246)
              ..lineTo(x + 22, 246)
              ..lineTo(x + 22, 290)
              ..close(),
            eye,
          );
        }
        canvas.drawPath(
          Path()
            ..moveTo(214, 318)
            ..lineTo(214, 340)
            ..lineTo(286, 340)
            ..lineTo(286, 318),
          Paint()
            ..color = TdcColors.accent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 16,
        );
        break;
    }
  }

  void _peers(Canvas canvas) {
    final link = Paint()
      ..color = TdcColors.info
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10;
    const pairs = [
      [Offset(60, 40), Offset(96, 161)],
      [Offset(440, 40), Offset(404, 161)],
    ];
    for (final pair in pairs) {
      final path = Path()
        ..moveTo(pair[1].dx, pair[1].dy)
        ..lineTo(pair[0].dx, pair[0].dy);
      canvas.drawPath(_dashed(path, 16, 14), link);
      final r = Rect.fromCenter(center: pair[0], width: 44, height: 44);
      canvas.drawRect(r, Paint()..color = TdcColors.bg);
      canvas.drawRect(r, link);
    }
  }

  void _node(Canvas canvas, Offset c, bool solid, Color color, double r) {
    if (solid) {
      canvas.drawCircle(c, r, Paint()..color = color);
      return;
    }
    canvas.drawCircle(c, r, Paint()..color = TdcColors.bg);
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 12);
  }

  static Path _dashed(Path source, double on, double off) {
    final out = Path();
    for (final PathMetric m in source.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        out.addPath(m.extractPath(d, math.min(d + on, m.length)), Offset.zero);
        d += on + off;
      }
    }
    return out;
  }

  @override
  bool shouldRepaint(TdcMascotPainter old) =>
      old.pose != pose ||
      old.sweep != sweep ||
      old.blink != blink ||
      old.lit != lit ||
      old.pulse != pulse;
}
