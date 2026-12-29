import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/features/scanner/scanner_service.dart';

IndexedFile _file(String id, {String? uri, String? sourceKind}) => IndexedFile(
  id: id,
  sourceId: 'media',
  contentUri: uri ?? 'content://media/$id',
  displayName: '$id.jpg',
  mediaKind: MediaKind.image,
  scanGeneration: 1,
  sourceKind: sourceKind,
);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late StorageInventoryRepositoryImpl repository;

  setUp(() async {
    // Sem pasta de dados: fica só em memória.
    repository = StorageInventoryRepositoryImpl();
    await repository.beginScan();
  });

  Future<List<String>> staged() async => [
    for (final file in await repository.stagedFiles()) file.id,
  ];

  test('juntar muitos ficheiros não fica mais lento', () async {
    final watch = Stopwatch()..start();
    for (var i = 0; i < 8000; i += 250) {
      await repository.stageFiles([
        for (var k = i; k < i + 250; k++) _file('$k'),
      ]);
    }
    expect(repository.stagedFileCount, 8000);
    // Comparar com todos os anteriores leva vários segundos.
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });

  test('um repetido de melhor origem substitui o anterior', () async {
    await repository.stageFiles([
      _file('a', uri: 'content://x', sourceKind: 'media_store'),
    ]);
    await repository.stageFiles([
      _file('b', uri: 'content://x', sourceKind: 'whatsapp_media'),
      _file('c', uri: 'content://x', sourceKind: 'saf'),
    ]);
    expect(await staged(), ['b']);
  });

  test('o que foi apagado pode voltar a ser encontrado', () async {
    await repository.stageFiles([_file('a')]);
    await repository.removeFiles(['a']);
    expect(await staged(), isEmpty);
    await repository.stageFiles([
      _file('a', uri: 'content://y'),
      _file('b', uri: 'content://media/a'),
    ]);
    expect(await staged(), ['a', 'b']);
  });

  test('um identificador reutilizado liberta o endereço anterior', () async {
    await repository.stageFiles([_file('a', uri: 'content://x')]);
    await repository.stageFiles([_file('a', uri: 'content://y')]);
    await repository.stageFiles([_file('b', uri: 'content://x')]);
    expect(await staged(), ['a', 'b']);
  });

  test('uma análise nova não se lembra da anterior', () async {
    await repository.stageFiles([_file('a')]);
    await repository.discardScan();
    await repository.beginScan();
    await repository.stageFiles([
      _file('a', uri: 'content://y'),
      _file('b', uri: 'content://media/a'),
    ]);
    expect(await staged(), ['a', 'b']);
  });

  test('analisar em pausa continua a mesma análise', () async {
    const channel = MethodChannel('ao.libre.fileman/storage');
    final gate = Completer<void>();
    final started = Completer<void>();
    var scans = 0;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      switch (call.method) {
        case 'checkMediaPermissions':
          scans++;
          return {'granted': true, 'denied': false, 'limited': false};
        case 'isManageExternalStorageGranted':
          return false;
        case 'getVolumes':
          return <Object>[];
        case 'queryMedia':
          final args = call.arguments as Map;
          if (args['mediaType'] != 'image' || (args['offset'] ?? 0) != 0) {
            return <Object>[];
          }
          if (!started.isCompleted) started.complete();
          await gate.future;
          return [
            {'id': '1', 'uri': 'content://media/1', 'mediaKind': 'image'},
          ];
      }
      return null;
    });
    addTearDown(
      () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );

    final scanner = ScannerService(repository);
    final first = scanner.scan();
    await started.future;
    await scanner.pause();
    final second = scanner.scan();
    await pumpEventQueue();
    expect(scanner.status, ScannerStatus.scanning);
    gate.complete();
    await Future.wait([first, second]);
    expect(scans, 1);
    expect(scanner.status, ScannerStatus.completed);
    expect((await repository.queryFiles()).single.id, 'file_1');
  });
}
