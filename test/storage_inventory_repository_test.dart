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

  test('registos antigos passam para receipts.jsonl na primeira abertura', () async {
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

      // O ficheiro novo existe e o antigo perdeu a lista de receitas.
      final receiptsFile = File('${directory.path}/receipts.jsonl');
      expect(await receiptsFile.exists(), isTrue);
      final updated = jsonDecode(await indexFile.readAsString()) as Map<String, dynamic>;
      expect(updated.containsKey('receipts'), isFalse);
    } finally {
      await directory.delete(recursive: true);
    }
  });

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
}
