import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/features/library/library_screen.dart';

import 'support/fake_storage_channel.dart';

IndexedFile _video(String name, int size, String folder) => IndexedFile(
  id: name,
  sourceId: 'mediastore_external',
  contentUri: 'content://media/$name',
  displayName: name,
  relativePath: folder,
  sizeBytes: size,
  mediaKind: MediaKind.video,
  scanGeneration: 1,
);

void main() {
  Future<void> pumpLibrary(WidgetTester tester) async {
    FakeStorageChannel().install();
    late StorageInventoryRepositoryImpl repository;
    await tester.runAsync(() async {
      final directory = Directory.systemTemp.createTempSync('library');
      addTearDown(() => directory.deleteSync(recursive: true));
      repository = StorageInventoryRepositoryImpl(storageDirectory: directory);
      await repository.beginScan();
      await repository.stageFiles([
        _video('a_pequeno.mp4', gb, 'Movies/'),
        _video('z_grande.mp4', 5 * gb, 'DCIM/Camera/'),
        _video('fora.mp4', 9 * gb, 'Outra/'),
      ]);
      await repository.publishScan();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.warm(),
        home: LibraryScreen(
          repository: repository,
          arguments: const {
            'title': 'Vídeos',
            'fileIds': ['a_pequeno.mp4', 'z_grande.mp4'],
            'sort': 'largest',
            'showFolders': true,
          },
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
  }

  testWidgets('mostra os maiores primeiro e as pastas maiores', (tester) async {
    await pumpLibrary(tester);
    expect(find.text('Pastas maiores'), findsOneWidget);
    expect(find.text('DCIM/Camera'), findsOneWidget);
    expect(find.text('Outra'), findsNothing);
    expect(
      tester.getTopLeft(find.text('z_grande.mp4')).dy,
      lessThan(tester.getTopLeft(find.text('a_pequeno.mp4')).dy),
    );
  });

  testWidgets('tocar numa pasta filtra; tocar outra vez mostra tudo', (
    tester,
  ) async {
    await pumpLibrary(tester);
    await tester.tap(find.text('DCIM/Camera'));
    await tester.pump();
    expect(find.text('z_grande.mp4'), findsOneWidget);
    expect(find.text('a_pequeno.mp4'), findsNothing);
    await tester.tap(find.text('DCIM/Camera').last);
    await tester.pump();
    expect(find.text('a_pequeno.mp4'), findsOneWidget);
  });

  testWidgets('mudar de pasta limpa a selecção escondida', (tester) async {
    await pumpLibrary(tester);
    await tester.tap(find.text('Selecionar todos'));
    await tester.pump();
    expect(find.byType(LibraryScreen), findsOneWidget);
    expect(tester.widget<Scaffold>(find.byType(Scaffold)).bottomNavigationBar,
        isNotNull);
    await tester.tap(find.text('Movies'));
    await tester.pump();
    expect(tester.widget<Scaffold>(find.byType(Scaffold)).bottomNavigationBar,
        isNull);
  });
}
