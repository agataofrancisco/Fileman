import 'package:flutter_test/flutter_test.dart';
import 'package:livre/main.dart';

void main() {
  testWidgets('LIVRE app renderiza o shell inicial', (tester) async {
    await tester.pumpWidget(const LivreApp());
    expect(find.text('LIVRE — scaffolding inicial. Em construção.'), findsOneWidget);
  });
}
