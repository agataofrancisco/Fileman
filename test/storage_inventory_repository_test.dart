import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/domain/entities/receipt_record.dart';

ReceiptRecord _receipt(String id, {DateTime? paid, bool corrected = false}) =>
    ReceiptRecord(
      fileId: id,
      category: 'receipt',
      paymentDate: paid,
      confidence: 0.9,
      reasonCodes: const ['texto-de-comprovativo'],
      taxonomyVersion: 'local-rules-v2',
      dateCorrectedByUser: corrected,
      updatedAt: DateTime(2026),
    );

void main() {
  test(
    'inventário permanece disponível após reiniciar o repositório',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'espaceiro-index-',
      );
      try {
        final firstRun = StorageInventoryRepositoryImpl(
          storageDirectory: directory,
        );
        await firstRun.setFiles([
          const IndexedFile(
            id: 'image-1',
            sourceId: 'all-files',
            contentUri: 'file:///storage/emulated/0/Pictures/image.jpg',
            displayName: 'image.jpg',
            mime: 'image/jpeg',
            sizeBytes: 1234,
            mediaKind: MediaKind.image,
            scanGeneration: 1,
          ),
        ]);
        await firstRun.flush();

        final nextRun = StorageInventoryRepositoryImpl(
          storageDirectory: directory,
        );
        final files = await nextRun.queryFiles();
        expect(files, hasLength(1));
        expect(files.single.displayName, 'image.jpg');
        expect(files.single.sizeBytes, 1234);
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );

  test('reconhecer não escreve inventory.json', () async {
    final directory = await Directory.systemTemp.createTemp('receipt_inv_');
    try {
      final repository = StorageInventoryRepositoryImpl(
        storageDirectory: directory,
      );
      await repository.saveReceipt(_receipt('a', paid: DateTime(2025, 2, 14)));
      await repository.flushReceipts();
      await repository.flush();
      final indexFile = File('${directory.path}/inventory.json');
      expect(await indexFile.exists(), isTrue);
      final inventory = await indexFile.readAsString();
      expect(inventory, isNot(contains('receipts')));
      final receiptsFile = File('${directory.path}/receipts.jsonl');
      expect(await receiptsFile.exists(), isTrue);
      expect(repository.receiptFor('a')?.paymentDate, DateTime(2025, 2, 14));
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test(
    'registos antigos passam para receipts.jsonl na primeira abertura',
    () async {
      final directory = await Directory.systemTemp.createTemp('receipt_mig_');
      try {
        // Escreve um inventory.json no formato legado, com receitas.
        final legacy = {
          'schemaVersion': 2,
          'files': [],
          'receipts': [_receipt('a', paid: DateTime(2024, 1, 9)).toJson()],
        };
        final indexFile = File('${directory.path}/inventory.json');
        await indexFile.writeAsString(jsonEncode(legacy));

        final repository = StorageInventoryRepositoryImpl(
          storageDirectory: directory,
        );
        await repository.queryFiles();
        expect(repository.receiptFor('a')?.paymentDate, DateTime(2024, 1, 9));

        // O ficheiro novo existe; o antigo perde a lista na gravação seguinte.
        final receiptsFile = File('${directory.path}/receipts.jsonl');
        expect(await receiptsFile.exists(), isTrue);
        await repository.flush();
        final updated =
            jsonDecode(await indexFile.readAsString()) as Map<String, dynamic>;
        expect(updated.containsKey('receipts'), isFalse);
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );

  test('removeFiles retira o registo de forma definitiva', () async {
    final directory = await Directory.systemTemp.createTemp('receipt_rm_');
    try {
      final repository = StorageInventoryRepositoryImpl(
        storageDirectory: directory,
      );
      await repository.saveReceipt(_receipt('a'));
      await repository.saveReceipt(_receipt('b'));
      await repository.flushReceipts();
      expect(repository.receiptFor('a'), isNotNull);
      expect(repository.receiptFor('b'), isNotNull);

      await repository.removeFiles(['a']);
      expect(repository.receiptFor('a'), isNull);
      expect(repository.receiptFor('b'), isNotNull);

      // O registo apagado não volta ao recarregar o ficheiro.
      final nextRun = StorageInventoryRepositoryImpl(
        storageDirectory: directory,
      );
      await nextRun.queryFiles();
      expect(nextRun.receiptFor('a'), isNull);
      expect(nextRun.receiptFor('b'), isNotNull);
    } finally {
      await directory.delete(recursive: true);
    }
  });

  group('registo de comprovativos', () {
    late Directory directory;
    late File receipts;
    setUp(() {
      directory = Directory.systemTemp.createTempSync('receipts_');
      receipts = File('${directory.path}/receipts.jsonl');
    });
    tearDown(() => directory.deleteSync(recursive: true));

    StorageInventoryRepositoryImpl open() =>
        StorageInventoryRepositoryImpl(storageDirectory: directory);
    Future<StorageInventoryRepositoryImpl> reopen() async {
      final repository = open();
      await repository.queryFiles();
      return repository;
    }

    void writeLegacy(List<String> ids) =>
        File('${directory.path}/inventory.json').writeAsStringSync(
          jsonEncode({
            'schemaVersion': 2,
            'files': [],
            'receipts': [
              for (final id in ids)
                _receipt(id, paid: DateTime(2024), corrected: true).toJson(),
            ],
          }),
        );

    test('a data corrigida fica logo gravada', () async {
      await open().setPaymentDate('a', DateTime(2024, 1, 9));
      expect(
        (await reopen()).receiptFor('a')?.paymentDate,
        DateTime(2024, 1, 9),
      );
    });

    test('uma classificação feita à mão fica logo gravada', () async {
      await open().saveReceipt(_receipt('a'));
      expect((await reopen()).receiptFor('a'), isNotNull);
    });

    test('cada grupo só acrescenta os seus registos', () async {
      final repository = open();
      await repository.saveReceipt(_receipt('a'), persist: false);
      await repository.flushReceipts();
      final before = receipts.readAsStringSync();
      await repository.saveReceipt(_receipt('b'), persist: false);
      await repository.flushReceipts();
      final after = receipts.readAsStringSync();
      expect(after, startsWith(before));
      expect(after.length - before.length, lessThan(1000));
      expect(File('${directory.path}/inventory.json').existsSync(), isFalse);
    });

    test('um registo mudado durante a gravação não se perde', () async {
      final repository = open();
      await repository.saveReceipt(_receipt('a'), persist: false);
      final writing = repository.flushReceipts();
      await repository.setPaymentDate('a', DateTime(2024, 1, 9));
      await writing;
      await repository.flushReceipts();
      expect(
        (await reopen()).receiptFor('a')?.paymentDate,
        DateTime(2024, 1, 9),
      );
    });

    test('apagar durante uma gravação não repõe o registo', () async {
      final repository = open();
      await repository.saveReceipt(_receipt('a'), persist: false);
      await repository.saveReceipt(_receipt('b'), persist: false);
      final writing = repository.flushReceipts();
      await repository.removeFiles(['a']);
      await writing;
      final next = await reopen();
      expect(next.receiptFor('a'), isNull);
      expect(next.receiptFor('b'), isNotNull);
    });

    test('se a passagem falhar, os registos antigos não se perdem', () async {
      writeLegacy(['a', 'b']);
      // Uma pasta com o nome do temporário impede a escrita.
      final blocker = Directory('${receipts.path}.tmp')..createSync();
      final repository = await reopen();
      expect(repository.receipts, hasLength(2));
      await repository.flush();
      expect((await reopen()).receipts, hasLength(2));

      blocker.deleteSync();
      await repository.setPaymentDate('c', DateTime(2025));
      await repository.flush();
      final next = await reopen();
      expect(next.receipts.keys, containsAll(['a', 'b', 'c']));
      expect(next.receiptFor('a')?.dateCorrectedByUser, isTrue);
    });

    test('se a gravação falhar, fica por gravar e tenta de novo', () async {
      final repository = open();
      await repository.saveReceipt(_receipt('a'), persist: false);
      final blocker = Directory(receipts.path);
      await repository.queryFiles();
      blocker.createSync();
      await expectLater(
        repository.flushReceipts(),
        throwsA(isA<FileSystemException>()),
      );
      blocker.deleteSync();
      await repository.flushReceipts();
      expect((await reopen()).receiptFor('a'), isNotNull);
    });

    test('se a reescrita falhar ao apagar, o registo não volta', () async {
      final repository = open();
      await repository.saveReceipt(_receipt('a'));
      await repository.saveReceipt(_receipt('b'));
      final blocker = Directory('${receipts.path}.tmp')..createSync();
      await expectLater(
        repository.removeFiles(['a']),
        throwsA(isA<FileSystemException>()),
      );
      blocker.deleteSync();
      await repository.saveReceipt(_receipt('c'));
      expect((await reopen()).receipts.keys, ['b', 'c']);
    });

    test('se o registo não abrir, gravar falha e não apaga nada', () async {
      final blocked = Directory(receipts.path)..createSync();
      final repository = await reopen();
      await repository.saveReceipt(_receipt('a'), persist: false);
      await expectLater(
        repository.flushReceipts(),
        throwsA(isA<FileSystemException>()),
      );
      expect(blocked.existsSync(), isTrue);
    });

    test('um inventário danificado não esconde os comprovativos', () async {
      await open().saveReceipt(_receipt('a'));
      File('${directory.path}/inventory.json').writeAsStringSync('{');
      expect((await reopen()).receiptFor('a'), isNotNull);
    });
  });
}
