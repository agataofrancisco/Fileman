import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/domain/entities/receipt_record.dart';
import 'package:livre/domain/entities/review_suggestion.dart';
import 'package:livre/features/review/review_suggestions_service.dart';

IndexedFile _file({
  required String id,
  required MediaKind kind,
  String displayName = 'file',
  int sizeBytes = 1024,
  String? signature,
  String sourceKind = 'mediastore',
  String? relativePath,
  bool protected = false,
}) {
  return IndexedFile(
    id: id,
    sourceId: 'source',
    contentUri: 'content://media/$id',
    displayName: displayName,
    relativePath: relativePath,
    sizeBytes: sizeBytes,
    mediaKind: kind,
    contentSignature: signature,
    sourceKind: sourceKind,
    protected: protected,
    scanGeneration: 1,
  );
}

ReceiptRecord _receipt(String fileId, DateTime paymentDate) => ReceiptRecord(
  fileId: fileId,
  category: 'receipt',
  paymentDate: paymentDate,
  confidence: 0.9,
  reasonCodes: const ['recibo-detectado'],
  updatedAt: DateTime(2025),
);

void main() {
  late Directory directory;
  late StorageInventoryRepositoryImpl repository;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('espaceiro-suggest-');
    repository = StorageInventoryRepositoryImpl(storageDirectory: directory);
  });

  tearDown(() async {
    await directory.delete(recursive: true);
  });

  test('sugere comprovativos apenas depois de seis meses', () async {
    final now = DateTime(2025, 6, 15);
    await repository.setFiles([
      _file(id: 'elegivel', kind: MediaKind.document),
      _file(id: 'recente', kind: MediaKind.document),
      _file(
        id: 'antigo',
        kind: MediaKind.document,
        displayName: 'DOC-20230105-WA0001.pdf',
      ),
      _file(id: 'sem-data', kind: MediaKind.document),
    ]);
    await repository.saveReceipt(_receipt('elegivel', DateTime(2024, 10, 1)));
    await repository.saveReceipt(_receipt('recente', DateTime(2025, 4, 1)));
    await repository.saveReceipt(
      ReceiptRecord(
        fileId: 'sem-data',
        category: 'receipt',
        confidence: 0.9,
        updatedAt: now,
      ),
    );
    // Sem data de pagamento, vale a data do ficheiro.
    await repository.saveReceipt(
      ReceiptRecord(
        fileId: 'antigo',
        category: 'receipt',
        confidence: 0.9,
        updatedAt: now,
      ),
    );
    await repository.flush();

    final overview = await ReviewSuggestionsService(
      repository,
    ).build(now: now);

    final receipts = overview.suggestions
        .where((suggestion) => suggestion.kind == SuggestionKind.receipts)
        .toList();
    expect(receipts, hasLength(1));
    expect(receipts.single.fileIds, ['antigo', 'elegivel']);
    expect(receipts.single.title, 'Comprovativos com mais de 6 meses');
  });

  test('distingue vídeos grandes, capturas e duplicados verificados', () async {
    final now = DateTime(2025, 6, 15);
    await repository.setFiles([
      _file(
        id: 'video',
        kind: MediaKind.video,
        sizeBytes: 150 * 1024 * 1024,
      ),
      _file(
        id: 'captura',
        kind: MediaKind.image,
        displayName: 'Screenshot_2025.png',
      ),
      _file(id: 'dup-1', kind: MediaKind.image, signature: 'igual', displayName: 'dup-1.jpg'),
      _file(id: 'dup-2', kind: MediaKind.image, signature: 'igual', displayName: 'dup-2.jpg'),
    ]);

    final overview = await ReviewSuggestionsService(
      repository,
    ).build(now: now);
    final kinds = overview.suggestions.map((s) => s.kind).toSet();

    expect(kinds, contains(SuggestionKind.largeVideos));
    expect(kinds, contains(SuggestionKind.screenshots));
    expect(kinds, contains(SuggestionKind.duplicates));

    final duplicates = overview.suggestions.firstWhere(
      (s) => s.kind == SuggestionKind.duplicates,
    );
    expect(duplicates.count, 1);
    expect(duplicates.fileIds.toSet(), {'dup-1', 'dup-2'});
  });

  test('não sugere itens protegidos nem duplicados sem prova', () async {
    await repository.setFiles([
      _file(
        id: 'protegido',
        kind: MediaKind.video,
        sizeBytes: 500 * 1024 * 1024,
        protected: true,
      ),
      _file(id: 'a', kind: MediaKind.image, displayName: 'a.jpg'),
      _file(id: 'b', kind: MediaKind.image, displayName: 'b.jpg'),
    ]);
    await repository.saveReceipt(_receipt('protegido', DateTime(2020, 1, 1)));
    await repository.flush();

    final overview = await ReviewSuggestionsService(
      repository,
    ).build(now: DateTime(2025, 6, 15));

    expect(
      overview.suggestions.any((s) => s.kind == SuggestionKind.largeVideos),
      isFalse,
    );
    expect(
      overview.suggestions.any((s) => s.kind == SuggestionKind.duplicates),
      isFalse,
    );
    expect(
      overview.suggestions.any((s) => s.kind == SuggestionKind.receipts),
      isFalse,
    );
  });
}
