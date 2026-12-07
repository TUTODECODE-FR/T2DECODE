// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2026 TUTODECODE Association <contact@tutodecode.org>
//
// "Probe": the TUTODECODE mascot. An original geometric unit drawn in
// code (no asset): square body, horizontal visor, antenna node.
// Used only for empty states, search, P2P network state and offline mode.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

enum TdcMascotPose {
  /// Calm, waiting (empty screens).
  idle,

  /// Visor sweep (search in progress or search suggestions).
  scan,

  /// Antenna linked to two peers (P2P network).
  network,

  /// Antenna cut, visor dimmed (offline mode).
  offline,

  /// Visor lowered, info tone, never red (recoverable error).
  error,
}

class TdcMascot extends StatefulWidget {
  final TdcMascotPose pose;
  final double size;

  const TdcMascot({super.key, this.pose = TdcMascotPose.idle, this.size = 96});

  @override
  State<TdcMascot> createState() => _TdcMascotState();
}

class _TdcMascotState extends State<TdcMascot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant TdcMascot oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  void _syncAnimation() {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (widget.pose == TdcMascotPose.scan && !reduced) {
      if (!_sweep.isAnimating) _sweep.repeat(reverse: true);
    } else {
      _sweep.stop();
      _sweep.value = 0.5;
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: 'Mascotte TUTODECODE',
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: _sweep,
          builder: (_, __) => CustomPaint(
            painter: TdcMascotPainter(
              pose: widget.pose,
              sweep: TdcMotion.curve.transform(_sweep.value),
            ),
          ),
        ),
      ),
    );
  }
}

/// Painter exposed for golden or unit tests.
class TdcMascotPainter extends CustomPainter {
  final TdcMascotPose pose;

  /// 0..1 position of the scan beam inside the visor.
  final double sweep;

  TdcMascotPainter({required this.pose, this.sweep = 0.5});

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 24; // 24-unit grid, like the icon set
    final dimmed = pose == TdcMascotPose.offline;
    final line = dimmed ? TdcColors.textMuted : TdcColors.accent;
    final tone = pose == TdcMascotPose.error || pose == TdcMascotPose.network
        ? TdcColors.info
        : TdcColors.accent;

    final stroke = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1, u * 0.75)
      ..strokeJoin = StrokeJoin.miter;
    final fill = Paint()..color = line;

    // Body: square with chamfered top corners.
    final body = Path()
      ..moveTo(5 * u, 10 * u)
      ..lineTo(7 * u, 8 * u)
      ..lineTo(17 * u, 8 * u)
      ..lineTo(19 * u, 10 * u)
      ..lineTo(19 * u, 21 * u)
      ..lineTo(5 * u, 21 * u)
      ..close();
    canvas.drawPath(body, Paint()..color = TdcColors.surfaceAlt);
    canvas.drawPath(body, stroke);

    // Feet.
    canvas.drawLine(Offset(8 * u, 21 * u), Offset(8 * u, 22.5 * u), stroke);
    canvas.drawLine(Offset(16 * u, 21 * u), Offset(16 * u, 22.5 * u), stroke);

    // Antenna.
    final antennaTop = Offset(12 * u, 3.5 * u);
    if (pose == TdcMascotPose.offline) {
      canvas.drawLine(Offset(12 * u, 8 * u), Offset(12 * u, 6.5 * u), stroke);
      canvas.drawLine(Offset(12 * u, 5 * u), antennaTop, stroke);
      canvas.drawLine(
        Offset(10.5 * u, 6.5 * u),
        Offset(13.5 * u, 4.5 * u),
        stroke,
      );
    } else {
      canvas.drawLine(Offset(12 * u, 8 * u), antennaTop, stroke);
    }
    canvas.drawCircle(antennaTop, u * 1.1, Paint()..color = tone);

    // Network peers linked to the antenna node.
    if (pose == TdcMascotPose.network) {
      final link = Paint()
        ..color = TdcColors.info
        ..strokeWidth = math.max(1, u * 0.5);
      for (final peer in [Offset(3 * u, 4.5 * u), Offset(21 * u, 4.5 * u)]) {
        canvas.drawLine(antennaTop, peer, link);
        canvas.drawRect(
          Rect.fromCenter(center: peer, width: 2 * u, height: 2 * u),
          Paint()..color = TdcColors.info,
        );
      }
    }

    // Visor.
    final visorTop = pose == TdcMascotPose.error ? 12.5 * u : 11.5 * u;
    final visorHeight = pose == TdcMascotPose.error ? 2 * u : 3 * u;
    final visor = Rect.fromLTWH(8 * u, visorTop, 8 * u, visorHeight);
    canvas.drawRect(visor, Paint()..color = TdcColors.bg);
    canvas.drawRect(visor, stroke);

    switch (pose) {
      case TdcMascotPose.scan:
        final x = visor.left + u + (visor.width - 2 * u) * sweep;
        canvas.drawRect(
          Rect.fromCenter(
            center: Offset(x, visor.center.dy),
            width: 1.5 * u,
            height: visor.height - u,
          ),
          Paint()..color = TdcColors.accent,
        );
        break;
      case TdcMascotPose.offline:
        final dash = Paint()
          ..color = TdcColors.textMuted
          ..strokeWidth = math.max(1, u * 0.5);
        for (var i = 0; i < 3; i++) {
          final x = visor.left + 1.5 * u + i * 2.5 * u;
          canvas.drawLine(
            Offset(x, visor.center.dy),
            Offset(x + 1.2 * u, visor.center.dy),
            dash,
          );
        }
        break;
      case TdcMascotPose.error:
        canvas.drawRect(
          Rect.fromCenter(center: visor.center, width: 4 * u, height: 0.75 * u),
          Paint()..color = TdcColors.info,
        );
        break;
      case TdcMascotPose.idle:
      case TdcMascotPose.network:
        for (final dx in [-2 * u, 2 * u]) {
          canvas.drawRect(
            Rect.fromCenter(
              center: visor.center.translate(dx, 0),
              width: 1.25 * u,
              height: 1.25 * u,
            ),
            fill,
          );
        }
    }

    // Chest status line.
    canvas.drawLine(
      Offset(9 * u, 18 * u),
      Offset(15 * u, 18 * u),
      Paint()
        ..color = tone.withValues(alpha: dimmed ? 0.3 : 0.6)
        ..strokeWidth = math.max(1, u * 0.5),
    );
  }

  @override
  bool shouldRepaint(TdcMascotPainter old) =>
      old.pose != pose || old.sweep != sweep;
}
