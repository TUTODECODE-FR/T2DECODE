import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tutodecode/core/theme/app_theme.dart';
import 'package:tutodecode/core/widgets/tdc_bug_report.dart';
import 'package:tutodecode/core/widgets/tdc_feedback.dart';
import 'package:tutodecode/core/widgets/tdc_mascot.dart';
import 'package:tutodecode/core/widgets/tdc_states.dart';
import 'package:tutodecode/core/widgets/tdc_transitions.dart';
import 'package:tutodecode/core/widgets/tdc_widgets.dart';

Widget _app(Widget child) => MaterialApp(
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  testWidgets('action button: loading, then "Copié", then back', (t) async {
    final done = Completer<void>();
    await t.pumpWidget(
      _app(
        TdcActionButton(
          icon: Icons.copy,
          label: 'Copier',
          doneLabel: 'Copié',
          onPressed: () => done.future,
        ),
      ),
    );
    await t.tap(find.text('Copier'));
    await t.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    done.complete();
    await t.pumpAndSettle();
    expect(find.text('Copié'), findsOneWidget);
    await t.pump(TdcMotion.confirm);
    await t.pumpAndSettle();
    expect(find.text('Copier'), findsOneWidget);
  });

  testWidgets('action button: error resets and reports', (t) async {
    Object? caught;
    await t.pumpWidget(
      _app(
        TdcActionButton(
          icon: Icons.save,
          label: 'Enregistrer',
          onPressed: () async => throw StateError('disk'),
          onError: (e) => caught = e,
        ),
      ),
    );
    await t.tap(find.text('Enregistrer'));
    await t.pumpAndSettle();
    expect(caught, isA<StateError>());
    expect(find.text('Enregistrer'), findsOneWidget);
  });

  testWidgets('undo toast runs the callback and closes', (t) async {
    var undone = false;
    await t.pumpWidget(
      _app(
        Builder(
          builder: (c) => TextButton(
            onPressed: () => TdcToast.undoable(
              c,
              'Module supprimé',
              onUndo: () => undone = true,
            ),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await t.tap(find.text('go'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Module supprimé'), findsOneWidget);
    await t.tap(find.text('Annuler'));
    await t.pumpAndSettle();
    expect(undone, isTrue);
    expect(find.text('Module supprimé'), findsNothing);
  });

  testWidgets('toast closes by itself', (t) async {
    await t.pumpWidget(
      _app(
        Builder(
          builder: (c) => TextButton(
            onPressed: () => TdcToast.show(c, 'Enregistré'),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await t.tap(find.text('go'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Enregistré'), findsOneWidget);
    await t.pump(TdcMotion.toast);
    await t.pumpAndSettle();
    expect(find.text('Enregistré'), findsNothing);
  });

  test('bug report is anonymized', () {
    const r = TdcBugReport(
      where: 'Chat IA',
      summary: 'Ollama ne répond pas',
      details: 'GET http://192.168.1.20:11434 failed for jean@example.org '
          'in /Users/jean/Library mac aa:bb:cc:dd:ee:ff '
          'key 0123456789abcdef0123456789abcdef at 12:30:45',
    );
    final text = r.toText();
    expect(text, contains('<ip>'));
    expect(text, contains('<email>'));
    expect(text, contains('/Users/<user>'));
    expect(text, contains('<mac>'));
    expect(text, contains('<hex>'));
    expect(text, contains('12:30:45'));
    expect(text, isNot(contains('jean')));
    expect(text, contains('Écran : Chat IA'));
  });

  testWidgets('error state: action and report sheet, no red', (t) async {
    var retried = false;
    await t.pumpWidget(
      _app(
        TdcErrorState(
          title: 'Le relais met du temps à répondre',
          primary: TdcStateAction(
            icon: Icons.refresh,
            label: 'Réessayer',
            onPressed: () => retried = true,
          ),
          report: const TdcBugReport(
            where: 'Ghost Link',
            summary: 'Délai relais',
          ),
        ),
      ),
    );
    await t.tap(find.text('Réessayer'));
    await t.pumpAndSettle();
    expect(retried, isTrue);
    expect(find.text('Réessayer'), findsOneWidget);

    await t.tap(find.text('Signaler ce bug à l’équipe'));
    await t.pumpAndSettle();
    expect(find.text('Copier le rapport'), findsOneWidget);
    expect(find.textContaining('Rien n’est envoyé'), findsOneWidget);
  });

  testWidgets('empty state shows mascot and clickable suggestions', (t) async {
    String? picked;
    await t.pumpWidget(
      _app(
        TdcEmptyState(
          title: 'Aucun résultat',
          pose: TdcMascotPose.scan,
          suggestions: [TdcSuggestion('chmod', () => picked = 'chmod')],
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byType(TdcMascot), findsOneWidget);
    await t.tap(find.text('chmod'));
    expect(picked, 'chmod');
  });

  testWidgets('every mascot pose paints', (t) async {
    for (final pose in TdcMascotPose.values) {
      await t.pumpWidget(_app(TdcMascot(pose: pose)));
      await t.pump(const Duration(milliseconds: 100));
      expect(t.takeException(), isNull, reason: pose.name);
    }
  });

  testWidgets('skeleton and stagger stay still with reduced motion', (t) async {
    await t.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Column(
            children: [
              TdcSkeleton(width: 100),
              TdcStaggered(index: 3, child: Text('item')),
            ],
          ),
        ),
      ),
    );
    double opacity() => t
        .widget<FadeTransition>(
          find.descendant(
            of: find.byType(TdcSkeleton),
            matching: find.byType(FadeTransition),
          ),
        )
        .opacity
        .value;
    await t.pump(const Duration(milliseconds: 300));
    final first = opacity();
    await t.pump(const Duration(milliseconds: 400));
    expect(opacity(), first);
    expect(find.text('item'), findsOneWidget);
  });

  testWidgets('page route slides in and settles', (t) async {
    final key = GlobalKey<NavigatorState>();
    await t.pumpWidget(MaterialApp(navigatorKey: key, home: const Text('a')));
    unawaited(key.currentState!
        .push(TdcPageRoute<void>(builder: (_) => const Text('b'))));
    await t.pump();
    await t.pump(TdcMotion.base);
    expect(find.text('b'), findsOneWidget);
    await t.pumpAndSettle();
    expect(find.text('a'), findsNothing);
  });
}
