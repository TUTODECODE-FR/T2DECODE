import 'package:flutter_test/flutter_test.dart';
import 'package:tutodecode/features/ghost_ai/service/ollama_service.dart';

void main() {
  test('readCapped lit une petite réponse', () async {
    final r = await OllamaService.readCapped(
        Stream.fromIterable([
          [1, 2],
          [3]
        ]),
        10);
    expect(r, [1, 2, 3]);
  });

  test('readCapped refuse une réponse trop grande', () async {
    final s =
        Stream.fromIterable(List.generate(100, (_) => List.filled(10, 1)));
    expect(OllamaService.readCapped(s, 100), throwsFormatException);
  });
}
