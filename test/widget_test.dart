import 'package:flutter_test/flutter_test.dart';
import 'package:livre/main.dart';

void main() {
  testWidgets('Espaceiro abre no dashboard', (tester) async {
    await tester.pumpWidget(const LivreApp());
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Espaceiro'), findsOneWidget);
  });
}
