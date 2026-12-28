import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:livre/main.dart';

void main() {
  testWidgets('Espaceiro abre no Início', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: LivreApp()));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Espaceiro'), findsOneWidget);
  });
}
