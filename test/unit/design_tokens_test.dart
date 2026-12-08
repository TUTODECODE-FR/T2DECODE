import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tutodecode/core/theme/app_theme.dart';
import 'package:tutodecode/core/theme/tdc_icons.dart';

void main() {
  test('spacing follows the 4 px grid', () {
    for (final v in [
      TdcSpacing.xs,
      TdcSpacing.sm,
      TdcSpacing.ms,
      TdcSpacing.md,
      TdcSpacing.lg,
      TdcSpacing.xl,
      TdcSpacing.xxl,
    ]) {
      expect(v % 4, 0, reason: '$v');
    }
  });

  test('animations stay within 100-300 ms', () {
    for (final d in [TdcMotion.fast, TdcMotion.base, TdcMotion.slow]) {
      expect(d.inMilliseconds, inInclusiveRange(100, 300));
    }
    expect(TdcMotion.stagger.inMilliseconds, inInclusiveRange(30, 50));
  });

  test('curve is ease-out without overshoot', () {
    for (var t = 0.0; t <= 1.0; t += 0.05) {
      expect(TdcMotion.curve.transform(t), inInclusiveRange(0.0, 1.0));
    }
    expect(TdcMotion.curve.transform(1.0), closeTo(1.0, 1e-6));
  });

  test('mono style uses tabular figures', () {
    expect(TdcType.mono.fontFeatures,
        contains(const FontFeature.tabularFigures()));
  });

  test('icons come from Heroicons fonts', () {
    expect(TdcIcons.home.fontPackage, 'heroicons_flutter');
    expect(TdcIcons.done.fontPackage, 'heroicons_flutter');
    expect(TdcIcons.nav(TdcIcons.home, TdcIcons.homeActive, active: true),
        TdcIcons.homeActive);
  });

  testWidgets('motion collapses when animations are disabled', (tester) async {
    late Duration d;
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: Builder(builder: (c) {
        d = TdcMotion.of(c, TdcMotion.base);
        return const SizedBox();
      }),
    ));
    expect(d, Duration.zero);
  });
}
