import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/domain/entities/storage_source.dart';
import 'package:livre/domain/entities/storage_volume.dart';

IndexedFile _file(String id) => IndexedFile(
  id: id,
  sourceId: 'media',
  contentUri: 'content://media/$id',
  displayName: 'Ficheiro número $id.jpg',
  relativePath: 'DCIM/Câmara/',
  mime: 'image/jpeg',
  sizeBytes: 1000,
  modifiedAt: DateTime(2024, 5, 6, 7, 8),
  mediaKind: MediaKind.image,
  accessStatus: AccessStatus.accessible,
  scanGeneration: 1,
  volumeName: 'external_primary',
);

/// Maior intervalo em que o ecrã ficaria sem responder, e a duração total.
Future<(Duration, Duration)> _longestStall(Future<void> Function() work) async {
  final watch = Stopwatch()..start();
  var last = Duration.zero;
  var longest = Duration.zero;
  void tick() {
    final gap = watch.elapsed - last;
    if (gap > longest) longest = gap;
    last = watch.elapsed;
  }

  final timer = Timer.periodic(const Duration(milliseconds: 2), (_) => tick());
  await work();
  tick();
  timer.cancel();
  return (longest, watch.elapsed);
}

void main() {
  late Directory directory;
  late File inventory;

  StorageInventoryRepositoryImpl open() =>
      StorageInventoryRepositoryImpl(storageDirectory: directory);

  setUp(() {
    directory = Directory.systemTemp.createTempSync('inventory_persistence');
    inventory = File('${directory.path}/inventory.json');
  });
  tearDown(() => directory.deleteSync(recursive: true));

  test('guarda e volta a ler todos os campos', () async {
    final repository = open();
    await repository.setVolumes(const [
      StorageVolume(
        id: 'v',
        displayName: 'Interno',
        totalBytes: 128,
        freeBytes: 5,
        kind: 'internal',
        mounted: true,
      ),
    ]);
    await repository.updateSourcePermission('media', PermissionState.limited);
    await repository.setFiles([_file('a')]);

    final reopened = open();
    final file = (await reopened.getFile('a'))!;
    expect(file.displayName, 'Ficheiro número a.jpg');
    expect(file.relativePath, 'DCIM/Câmara/');
    expect(file.modifiedAt, DateTime(2024, 5, 6, 7, 8));
    expect(file.volumeName, 'external_primary');
    expect((await reopened.listVolumes()).single.freeBytes, 5);
    expect(
      (await reopened.listSources()).single.permissionState,
      PermissionState.limited,
    );
    expect(
      reopened.publishedAt!.millisecondsSinceEpoch,
      repository.publishedAt!.millisecondsSinceEpoch,
    );
  });

  test('o ecrã responde enquanto uma lista grande é lida e gravada', () async {
    final repository = open();
    await repository.setFiles([for (var i = 0; i < 60000; i++) _file('$i')]);

    final reopened = open();
    final (readStall, readTime) = await _longestStall(reopened.listSources);
    expect(readStall, lessThan(readTime * 0.5));

    await reopened.updateSourcePermission('media', PermissionState.granted);
    final (writeStall, writeTime) = await _longestStall(reopened.flush);
    expect(writeStall, lessThan(writeTime * 0.5));
  });

  test('uma entrada ilegível não esconde as outras', () async {
    await open().setFiles([_file('a'), _file('b'), _file('c')]);
    final json =
        jsonDecode(inventory.readAsStringSync()) as Map<String, dynamic>;
    ((json['files'] as List)[1] as Map)['mediaKind'] = 'holograma';
    json['volumes'] = [null];
    inventory.writeAsStringSync(jsonEncode(json));

    final files = await open().queryFiles();
    expect(files.map((file) => file.id), unorderedEquals(['a', 'c']));
  });

  test('uma lista ilegível só é substituída por uma análise nova', () async {
    await open().setFiles([_file('a'), _file('b')]);
    final text = inventory.readAsStringSync();
    final broken = text.substring(0, text.length ~/ 2);
    inventory.writeAsStringSync(broken);

    final repository = open();
    await repository.updateSourcePermission('media', PermissionState.granted);
    await repository.flush();
    expect(inventory.readAsStringSync(), broken);

    await repository.setFiles([_file('c')]);
    expect((await open().queryFiles()).single.id, 'c');
  });

  group('gravar só o que mudou', () {
    late StorageInventoryRepositoryImpl repository;

    setUp(() async {
      final first = open();
      await first.setSources(const [
        StorageSource(
          id: 'media',
          kind: StorageSourceKind.mediaStore,
          permissionState: PermissionState.granted,
          coverage: 'partial',
        ),
      ]);
      await first.setFiles([_file('a'), _file('b')]);
      repository = open();
      await repository.listSources();
      // Se voltar a aparecer, foi gravado.
      inventory.deleteSync();
    });

    test('a mesma permissão não grava', () async {
      await repository.updateSourcePermission('media', PermissionState.granted);
      await repository.flush();
      expect(inventory.existsSync(), isFalse);
      expect((await repository.listSources()).single.coverage, 'partial');
    });

    test('a mesma permissão não agenda gravação', () async {
      await repository.updateSourcePermission('media', PermissionState.granted);
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      expect(inventory.existsSync(), isFalse);
    });

    test('apagar o que não está na lista não grava', () async {
      await repository.removeFiles(['outro']);
      expect(inventory.existsSync(), isFalse);
    });

    test('uma permissão diferente fica gravada', () async {
      await repository.updateSourcePermission('media', PermissionState.denied);
      await repository.flush();
      expect(
        (await open().listSources()).single.permissionState,
        PermissionState.denied,
      );
    });

    test('uma mudança durante a gravação também fica gravada', () async {
      final first = repository.removeFiles(['a']);
      // Dá tempo a que a primeira gravação já tenha começado.
      await Future<void>.delayed(Duration.zero);
      expect((await repository.queryFiles()).single.id, 'b');
      final second = repository.removeFiles(['b']);
      await Future.wait([first, second]);
      expect(await open().queryFiles(), isEmpty);
    });

    test('depois de uma falha, a gravação seguinte guarda tudo', () async {
      final blocker = Directory('${inventory.path}.tmp')..createSync();
      await expectLater(
        repository.removeFiles(['a']),
        throwsA(isA<FileSystemException>()),
      );
      blocker.deleteSync();
      await repository.flush();
      expect((await open().queryFiles()).map((file) => file.id), ['b']);
    });
  });
}
