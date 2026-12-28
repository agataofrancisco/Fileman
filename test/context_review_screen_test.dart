import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/features/cleanup/cleanup_report_store.dart';
import 'package:livre/features/review/context_review_screen.dart';

import 'support/fake_storage_channel.dart';
import 'support/media_files.dart';

void main() {
  late FakeStorageChannel channel;
  final repository = StorageInventoryRepositoryImpl.shared;

  /// O inventário partilhado corre fora do relógio falso de `testWidgets`.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> pump(WidgetTester tester, {int startIndex = 0}) async {
    channel = FakeStorageChannel()..install();
    CleanupReportStore.shared
      ..clearHistory()
      ..clearPending();
    // A pasta de dados não existe nos testes: fica só em memória.
    await tester.runAsync(
      () => repository.setFiles([
        mediaFile('a', date: DateTime(2025, 3)),
        mediaFile('b', date: DateTime(2025, 3)),
      ]),
    );
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: '/lista/revisao',
      routes: [
        GoRoute(
          path: '/lista',
          builder: (_, _) => const Scaffold(body: Text('lista')),
          routes: [
            GoRoute(
              path: 'revisao',
              builder: (_, _) => ContextReviewScreen(
                arguments: {
                  'title': 'Fotos',
                  'fileIds': const ['a', 'b'],
                  'startIndex': startIndex,
                },
              ),
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp.router(theme: AppTheme.warm(), routerConfig: router),
    );
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await settle(tester);
  }

  testWidgets('começa no ficheiro tocado', (tester) async {
    await pump(tester, startIndex: 1);
    expect(find.text('b.jpg'), findsOneWidget);
  });

  testWidgets('remover tudo volta à lista', (tester) async {
    await pump(tester);
    await tap(tester, 'Marcar');
    await tap(tester, 'Marcar');
    await tap(tester, 'Rever selecção');
    expect(find.text('Março de 2025: 2 itens, 2 MB'), findsOneWidget);
    await tap(tester, 'Mover para a Reciclagem');
    await tap(tester, 'Concluir');
    expect(channel.requests.single.$1, 'trashUris');
    expect(find.text('lista'), findsOneWidget);
  });

  testWidgets('cancelar mantém a marca e não cria pendentes', (tester) async {
    await pump(tester);
    channel.dialogAnswers.add(false);
    await tap(tester, 'Marcar');
    await tap(tester, 'Rever selecção');
    await tap(tester, 'Mover para a Reciclagem');
    await tap(tester, 'Concluir');
    expect(find.text('1 marcado'), findsOneWidget);
    expect(CleanupReportStore.shared.pending, isEmpty);
  });

  testWidgets('o que falhou fica pendente para nova revisão', (tester) async {
    await pump(tester);
    channel.dialogLaunches = false;
    await tap(tester, 'Marcar');
    await tap(tester, 'Rever selecção');
    await tap(tester, 'Mover para a Reciclagem');
    await tap(tester, 'Concluir');
    expect(CleanupReportStore.shared.pending.single.id, 'a');
  });
}
