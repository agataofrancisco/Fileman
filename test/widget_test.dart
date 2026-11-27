import 'package:flutter_test/flutter_test.dart';
import 'package:livre/main.dart';

void main() {
  testWidgets('LIVRE app renderiza a tela de permissões', (tester) async {
    await tester.pumpWidget(const LivreApp());
    // A rota inicial é /permissions, que mostra o ecrã de permissões
    expect(find.text('Aceder aos seus ficheiros'), findsOneWidget);
  });
}
