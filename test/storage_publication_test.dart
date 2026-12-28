import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/indexed_file.dart';

IndexedFile _file({
  required String id,
  String sourceId = 'mediastore_external',
  String? signature,
  String? sourceKind,
  String displayName = 'image.jpg',
  int sizeBytes = 1024,
  MediaKind mediaKind = MediaKind.image,
}) {
  return IndexedFile(
    id: id,
    sourceId: sourceId,
    contentUri: 'content://media/$id',
    displayName: displayName,
    sizeBytes: sizeBytes,
    mediaKind: mediaKind,
    contentSignature: signature,
    sourceKind: sourceKind,
    scanGeneration: 1,
  );
}

void main() {
  late Directory directory;
  late StorageInventoryRepositoryImpl repository;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('espaceiro-scan-');
    repository = StorageInventoryRepositoryImpl(storageDirectory: directory);
  });

  tearDown(() async {
    await directory.delete(recursive: true);
  });

  test('a análise em preparação não substitui a versão publicada', () async {
    await repository.setFiles([_file(id: 'antigo')]);

    await repository.beginScan();
    await repository.stageFiles([_file(id: 'novo')]);

    final published = await repository.queryFiles();
    expect(published.map((file) => file.id), ['antigo']);
    expect(repository.stagedFileCount, 1);

    final preview = await repository.queryFiles(includeStaged: true);
    expect(preview.map((file) => file.id).toSet(), {'antigo', 'novo'});
  });

  test('descartar a análise conserva o inventário publicado', () async {
    await repository.setFiles([_file(id: 'antigo')]);
    await repository.beginScan();
    await repository.stageFiles([_file(id: 'incompleto')]);

    await repository.discardScan();

    expect(
      (await repository.queryFiles()).map((file) => file.id),
      ['antigo'],
    );
    expect(repository.stagedFileCount, 0);
    expect(repository.isStaging, isFalse);
  });

  test('publicar substitui o inventário e conserva a identidade dos ids', () async {
    await repository.setFiles([
      _file(id: 'id-publicado', signature: 'sig-1'),
    ]);

    await repository.beginScan();
    await repository.stageFiles([
      _file(
        id: 'id-novo',
        signature: 'sig-1',
        sourceId: 'shared_storage_all_files',
        sourceKind: 'shared_storage_all_files',
      ),
      _file(id: 'id-extra', signature: 'sig-2'),
    ]);
    final publishedAt = await repository.publishScan();

    final files = await repository.queryFiles();
    expect(files, hasLength(2));
    final preserved = files.firstWhere(
      (file) => file.contentSignature == 'sig-1',
    );
    expect(preserved.id, 'id-publicado');
    expect(preserved.sourceId, 'shared_storage_all_files');
    expect(repository.hasPublishedSnapshot, isTrue);
    expect(repository.publishedAt, publishedAt);
    expect(repository.stagedFileCount, 0);
  });

  test('a mesma identidade em duas fontes gera um único item', () async {
    await repository.beginScan();
    await repository.stageFiles([
      _file(
        id: 'media-store',
        signature: 'sig-partilhada',
        sourceId: 'mediastore_external',
        sourceKind: 'media_store',
      ),
      _file(
        id: 'whatsapp',
        signature: 'sig-partilhada',
        sourceId: 'whatsapp_media',
        sourceKind: 'whatsapp_media',
      ),
    ]);
    await repository.publishScan();

    final files = await repository.queryFiles();
    expect(files, hasLength(1));
    expect(files.single.sourceKind, 'whatsapp_media');
  });

  test('a correção da data de pagamento sobrevive a reabrir a app', () async {
    await repository.setFiles([_file(id: 'doc-1')]);
    final paymentDate = DateTime(2024, 1, 31);
    await repository.setPaymentDate('doc-1', paymentDate);
    await repository.flushReceipts();
    await repository.flush();

    final reopened = StorageInventoryRepositoryImpl(
      storageDirectory: directory,
    );
    await reopened.queryFiles();

    final record = reopened.receiptFor('doc-1');
    expect(record, isNotNull);
    expect(record!.paymentDate, paymentDate);
    expect(record.dateCorrectedByUser, isTrue);
    expect(record.isEligible(DateTime(2024, 7, 31)), isTrue);
  });
}
