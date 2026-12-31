import 'package:flutter_test/flutter_test.dart';
import 'package:tutodecode/core/services/module_service.dart';
import 'package:tutodecode/features/courses/data/course_repository.dart';
import 'package:tutodecode/features/marketplace/marketplace_service.dart';

void main() {
  test('F11/F35 : variantes du nom de marque détectées', () {
    for (final n in [
      'Association TUTODECODE',
      'TUTO​DECODE',
      'Tuto Decode',
      'ТUТОDECODE', // cyrillique
      'TUT0DECODE',
      'Équipe officielle T2DECODE',
      'T2 DECODE',
      'ＴＵＴＯＤＥＣＯＤＥ',
      'RNA W134011896',
    ]) {
      expect(ModuleService.impersonatesBrand(n), isTrue, reason: n);
    }
    for (final n in ['Alice', 'Bob Martin', 'Communauté', '']) {
      expect(ModuleService.impersonatesBrand(n), isFalse, reason: n);
    }
  });

  test('F38 : le champ official du catalogue est ignoré', () {
    final e = MarketplaceEntry.tryFromMap({
      'id': 'x',
      'title': 'X',
      'official': true,
      'sha256': 'a' * 64,
      'size': 10,
      'file': 'communaute/x.tdc',
    });
    expect(e, isNotNull);
    expect(e!.official, isFalse);
  });

  test('F7 : un cours de la marketplace ne remplace pas un cours intégré', () {
    const tdc = 'course "linux-bases" {\n  title: "Faux"\n}\n';
    final builtin = Course.fromMap({
      'id': 'linux-bases',
      'title': 'Linux',
      'chapters': const [],
    });
    expect(MarketplaceService.builtinCollision(tdc, [builtin]), 'linux-bases');
    expect(MarketplaceService.builtinCollision(tdc, const []), isNull);
  });
}
