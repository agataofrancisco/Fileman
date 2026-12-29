import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:livre/app/di/app_module.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/features/ocr/ocr_service.dart';
import 'package:livre/features/receipts/receipt_scan_controller.dart';
import 'package:livre/features/scanner/scan_status_provider.dart';
import 'package:livre/features/scanner/scanner_service.dart';

import 'support/media_files.dart';

const _text = 'MULTICAIXA Express\nData - Hora 14/02/2025\nMontante 10';

class _FakeOcr implements OcrService {
  final List<String> read = [];
  OcrResult Function(String uri) answer = (_) =>
      const OcrResult(success: true, text: _text);
  Completer<void>? gate;

  @override
  Future<OcrResult> recognizeTextFromUri(
    String uri, {
    bool isPdf = false,
  }) async {
    read.add('${uri.split('/').last}${isPdf ? '.pdf' : ''}');
    await gate?.future;
    return answer(uri);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeStatus extends ScanStatusNotifier {
  @override
  ScannerStatus build() => ScannerStatus.idle;
  void emit(ScannerStatus value) => state = value;
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late StorageInventoryRepositoryImpl repository;
  late _FakeOcr ocr;
  late ProviderContainer container;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('receipt_scan');
    repository = StorageInventoryRepositoryImpl(storageDirectory: directory);
    ocr = _FakeOcr();
    container = ProviderContainer(
      overrides: [
        inventoryRepositoryProvider.overrideWithValue(repository),
        ocrServiceProvider.overrideWithValue(ocr),
        scanStatusProvider.overrideWith(_FakeStatus.new),
      ],
    );
  });

  tearDown(() async {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    container.dispose();
    await repository.flush();
    directory.deleteSync(recursive: true);
  });

  ReceiptScanState state() => container.read(receiptScanProvider);

  Future<void> until(bool Function() condition) async {
    for (var i = 0; i < 400 && !condition(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(condition(), isTrue, reason: '${state().phase} ${ocr.read}');
  }

  Future<void> untilPhase(ReceiptScanPhase phase) =>
      until(() => state().phase == phase);

  test('nomes sem abrir, depois PDF, depois imagens mais velhas', () async {
    await repository.setFiles([
      mediaFile('nova', date: DateTime(2026)),
      mediaFile('velha', date: DateTime(2020)),
      mediaFile('doc', kind: MediaKind.document, name: 'a.pdf'),
      mediaFile(
        'nome',
        kind: MediaKind.document,
        name: 'comprovativo_20250301_101500_1_signed.pdf',
      ),
      mediaFile('camara', path: 'DCIM/Camera'),
    ]);
    await untilPhase(ReceiptScanPhase.done);
    expect(ocr.read, ['doc.pdf']);
    expect(repository.receiptFor('nome')?.paymentDate, DateTime(2025, 3));
    expect(repository.receiptFor('velha'), isNull);
    expect(repository.receiptFor('camara'), isNull);
    expect(state().photosLeft, 2);

    // Só as fotos são lidas depois de pedir.
    await container.read(receiptScanProvider.notifier).readPhotos();
    await untilPhase(ReceiptScanPhase.done);
    expect(ocr.read, ['doc.pdf', 'velha', 'nova']);
    expect(repository.receiptFor('velha')?.paymentDate, DateTime(2025, 2, 14));
    expect(state().photosLeft, 0);
  });

  test('o texto lido nunca é gravado', () async {
    await repository.setFiles([
      mediaFile('a', kind: MediaKind.document, name: 'a.pdf'),
    ]);
    await untilPhase(ReceiptScanPhase.done);
    await repository.flushReceipts();
    final saved = File('${directory.path}/receipts.jsonl').readAsStringSync();
    expect(saved, contains('texto-de-comprovativo'));
    expect(saved, isNot(contains('MULTICAIXA')));
    // inventory.json não recebe receitas
    final inventory = File('${directory.path}/inventory.json')
        .readAsStringSync();
    expect(inventory, isNot(contains('texto-de-comprovativo')));
  });

  test('não volta a ler o que já foi lido', () async {
    ocr.answer = (_) => const OcrResult(success: true, text: 'outra coisa');
    await repository.setFiles([
      mediaFile('a', kind: MediaKind.document, name: 'a.pdf'),
    ]);
    await untilPhase(ReceiptScanPhase.done);
    expect(repository.receiptFor('a')?.isReceipt, isFalse);
    await container.read(receiptScanProvider.notifier).resume();
    expect(ocr.read, ['a.pdf']);
  });

  test('pára em segundo plano e retoma nos que faltam', () async {
    await repository.setFiles([
      mediaFile(
        'a',
        date: DateTime(2020),
        kind: MediaKind.document,
        name: 'a.pdf',
      ),
      mediaFile(
        'b',
        date: DateTime(2021),
        kind: MediaKind.document,
        name: 'b.pdf',
      ),
    ]);
    ocr.gate = Completer();
    state();
    await until(() => ocr.read.isNotEmpty);
    for (final next in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      binding.handleAppLifecycleStateChanged(next);
    }
    ocr.gate!.complete();
    await untilPhase(ReceiptScanPhase.paused);
    expect(ocr.read, ['a.pdf']);
    for (final next in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      binding.handleAppLifecycleStateChanged(next);
    }
    await untilPhase(ReceiptScanPhase.done);
    expect(ocr.read, ['a.pdf', 'b.pdf']);
    expect((state().done, state().total), (2, 2));
  });

  test('espera pelo fim da análise', () async {
    await repository.setFiles([
      mediaFile('a', kind: MediaKind.document, name: 'a.pdf'),
    ]);
    container.listen(scanStatusProvider, (_, _) {});
    final status = container.read(scanStatusProvider.notifier) as _FakeStatus
      ..emit(ScannerStatus.scanning);
    state();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(ocr.read, isEmpty);
    status.emit(ScannerStatus.completed);
    await untilPhase(ReceiptScanPhase.done);
    expect(ocr.read, ['a.pdf']);
  });

  test('um ficheiro ilegível não pára os outros', () async {
    ocr.answer = (uri) => uri.endsWith('a')
        ? const OcrResult(success: false, isFileUnreadable: true)
        : const OcrResult(success: true, text: _text);
    await repository.setFiles([
      mediaFile('a', date: DateTime(2020)),
      mediaFile('b', date: DateTime(2021)),
    ]);
    await container.read(receiptScanProvider.notifier).readPhotos();
    await untilPhase(ReceiptScanPhase.done);
    expect(state().unread, 1);
    expect(repository.receiptFor('a'), isNull);
    expect(repository.receiptFor('b')?.isReceipt, isTrue);
  });

  test('se o leitor falhar sempre, pára com erro e pode recomeçar', () async {
    ocr.answer = (_) => const OcrResult(success: false, error: 'modelo');
    await repository.setFiles([
      for (var i = 0; i < 30; i++)
        mediaFile('f$i', date: DateTime(2020, 1, i + 1)),
    ]);
    await container.read(receiptScanProvider.notifier).readPhotos();
    await untilPhase(ReceiptScanPhase.error);
    expect(ocr.read, hasLength(10));
    ocr.answer = (_) => const OcrResult(success: true, text: _text);
    await container.read(receiptScanProvider.notifier).retry();
    expect(state().phase, ReceiptScanPhase.done);
    expect(repository.receipts, hasLength(30));
  });

  test('uma data corrigida ou um recibo confirmado não mudam', () async {
    await repository.setFiles([mediaFile('a'), mediaFile('b')]);
    await repository.setPaymentDate('a', DateTime(2024, 1, 9));
    await repository.saveReceipt(receipt('b', paid: DateTime(2023)));
    await untilPhase(ReceiptScanPhase.done);
    expect(ocr.read, isEmpty);
    expect(repository.receiptFor('a')?.paymentDate, DateTime(2024, 1, 9));
  });

  test('corrigir a data durante a leitura prevalece', () async {
    await repository.setFiles([
      mediaFile('a', kind: MediaKind.document, name: 'a.pdf'),
    ]);
    ocr.gate = Completer();
    state();
    await until(() => ocr.read.isNotEmpty);
    await repository.setPaymentDate('a', DateTime(2024, 1, 9));
    ocr.gate!.complete();
    await untilPhase(ReceiptScanPhase.done);
    expect(repository.receiptFor('a')?.paymentDate, DateTime(2024, 1, 9));
  });

  test('indicar a data de pagamento torna o documento comprovativo', () async {
    await repository.saveReceipt(
      receipt('a', category: 'other', confidence: 0),
    );
    await repository.setPaymentDate('a', DateTime(2024, 1, 9));
    final record = repository.receiptFor('a')!;
    expect((record.isReceipt, record.confidence), (true, 1.0));
  });

  test('ficheiros de uma análise nova entram logo a seguir', () async {
    await repository.setFiles([
      mediaFile('a', kind: MediaKind.document, name: 'a.pdf'),
    ]);
    ocr.gate = Completer();
    state();
    await until(() => ocr.read.isNotEmpty);
    await repository.setFiles([
      mediaFile('a', kind: MediaKind.document, name: 'a.pdf'),
      mediaFile('b', kind: MediaKind.document, name: 'b.pdf'),
    ]);
    await container.read(receiptScanProvider.notifier).resume();
    ocr.gate!.complete();
    await until(() => ocr.read.length == 2);
    await untilPhase(ReceiptScanPhase.done);
    expect(ocr.read, ['a.pdf', 'b.pdf']);
  });

  test('só lê PDF sem pedir as fotos', () async {
    await repository.setFiles([
      mediaFile('doc', kind: MediaKind.document, name: 'a.pdf'),
      mediaFile('foto', date: DateTime(2020)),
    ]);
    await untilPhase(ReceiptScanPhase.done);
    expect(ocr.read, ['doc.pdf']);
    expect(repository.receiptFor('foto'), isNull);
    expect(state().photosLeft, 1);
    expect(state().isReadingPhotos, isFalse);
  });

  test('lê fotos só depois de readPhotos()', () async {
    await repository.setFiles([
      mediaFile('doc', kind: MediaKind.document, name: 'a.pdf'),
      mediaFile('foto', date: DateTime(2020)),
    ]);
    await untilPhase(ReceiptScanPhase.done);
    expect(ocr.read, ['doc.pdf']);
    expect(repository.receiptFor('foto'), isNull);
    expect(state().photosLeft, 1);

    await container.read(receiptScanProvider.notifier).readPhotos();
    await untilPhase(ReceiptScanPhase.done);
    expect(ocr.read, ['doc.pdf', 'foto']);
    expect(repository.receiptFor('foto')?.isReceipt, isTrue);
    expect(state().photosLeft, 0);
    expect(state().isReadingPhotos, isFalse);
  });

  test('stopPhotos pára após a foto em curso', () async {
    ocr.gate = Completer();
    await repository.setFiles([
      mediaFile('foto1', date: DateTime(2020)),
      mediaFile('foto2', date: DateTime(2021)),
    ]);
    state();
    await untilPhase(ReceiptScanPhase.done);
    expect(state().photosLeft, 2);

    unawaited(container.read(receiptScanProvider.notifier).readPhotos());
    await until(() => ocr.read.isNotEmpty);
    container.read(receiptScanProvider.notifier).stopPhotos();
    ocr.gate!.complete();
    await untilPhase(ReceiptScanPhase.done);
    expect(ocr.read, ['foto1']);
    expect(state().photosLeft, 1);
    expect(state().isReadingPhotos, isFalse);
  });

  test('não retoma fotos ao recriar o controlador', () async {
    await repository.setFiles([
      mediaFile('a', date: DateTime(2020)),
      mediaFile('b', date: DateTime(2021)),
    ]);
    await untilPhase(ReceiptScanPhase.done);
    ocr.gate = Completer();
    unawaited(container.read(receiptScanProvider.notifier).readPhotos());
    await until(() => ocr.read.isNotEmpty);
    // A app fecha a meio da primeira foto.
    container.dispose();
    ocr.gate!.complete();
    container = ProviderContainer(
      overrides: [
        inventoryRepositoryProvider.overrideWithValue(repository),
        ocrServiceProvider.overrideWithValue(ocr),
        scanStatusProvider.overrideWith(_FakeStatus.new),
      ],
    );
    await untilPhase(ReceiptScanPhase.done);
    expect(ocr.read, ['a']);
    expect(state().photosLeft, 2);
  });

  List<IndexedFile> photos(int count) => [
    for (var i = 0; i < count; i++)
      mediaFile('f$i', date: DateTime(2020, 1, i + 1)),
  ];

  void hide() {
    for (final next in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      binding.handleAppLifecycleStateChanged(next);
    }
  }

  void show() {
    for (final next in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      binding.handleAppLifecycleStateChanged(next);
    }
  }

  test('as fotos pedidas continuam depois de sair e voltar', () async {
    await repository.setFiles(photos(3));
    await untilPhase(ReceiptScanPhase.done);
    ocr.gate = Completer();
    unawaited(container.read(receiptScanProvider.notifier).readPhotos());
    await until(() => ocr.read.isNotEmpty);
    hide();
    ocr.gate!.complete();
    await untilPhase(ReceiptScanPhase.paused);
    show();
    await untilPhase(ReceiptScanPhase.done);
    expect(ocr.read, ['f0', 'f1', 'f2']);
  });

  test('o progresso conta as fotos', () async {
    await repository.setFiles(photos(3));
    await untilPhase(ReceiptScanPhase.done);
    ocr.gate = Completer();
    unawaited(container.read(receiptScanProvider.notifier).readPhotos());
    await until(() => ocr.read.isNotEmpty);
    expect((state().done, state().total), (0, 3));
    expect(state().isReadingPhotos, isTrue);
    ocr.gate!.complete();
    await untilPhase(ReceiptScanPhase.done);
  });

  test('tentar novamente um PDF não lê fotos sem pedido', () async {
    ocr.answer = (_) => const OcrResult(success: false, isFileUnreadable: true);
    await repository.setFiles([
      mediaFile('doc', kind: MediaKind.document, name: 'a.pdf'),
      ...photos(2),
    ]);
    await untilPhase(ReceiptScanPhase.done);
    await container.read(receiptScanProvider.notifier).retry();
    expect(ocr.read, ['doc.pdf', 'doc.pdf']);
  });

  test('parar em pausa não estraga o pedido seguinte', () async {
    await repository.setFiles(photos(3));
    await untilPhase(ReceiptScanPhase.done);
    final scan = container.read(receiptScanProvider.notifier);
    ocr.gate = Completer();
    unawaited(scan.readPhotos());
    await until(() => ocr.read.isNotEmpty);
    hide();
    ocr.gate!.complete();
    await untilPhase(ReceiptScanPhase.paused);
    scan.stopPhotos();
    expect(state().isReadingPhotos, isFalse);
    show();
    await untilPhase(ReceiptScanPhase.done);
    expect(ocr.read, ['f0']);
    await scan.readPhotos();
    expect(ocr.read, ['f0', 'f1', 'f2']);
  });

  test('pedir as fotos durante os PDF lê-as a seguir', () async {
    await repository.setFiles([
      mediaFile('doc', kind: MediaKind.document, name: 'a.pdf'),
      ...photos(1),
    ]);
    ocr.gate = Completer();
    state();
    await until(() => ocr.read.isNotEmpty);
    unawaited(container.read(receiptScanProvider.notifier).readPhotos());
    ocr.gate!.complete();
    await until(() => ocr.read.length == 2);
    await untilPhase(ReceiptScanPhase.done);
    expect(ocr.read, ['doc.pdf', 'f0']);
  });

  test('depois de um erro, pedir as fotos volta a ler', () async {
    ocr.answer = (_) => const OcrResult(success: false, error: 'modelo');
    await repository.setFiles(photos(12));
    final scan = container.read(receiptScanProvider.notifier);
    await scan.readPhotos();
    await untilPhase(ReceiptScanPhase.error);
    expect(state().photosLeft, 12);
    expect(state().isReadingPhotos, isFalse);
    ocr.answer = (_) => const OcrResult(success: true, text: _text);
    await scan.readPhotos();
    expect(repository.receipts, hasLength(12));
  });

  test('um erro termina o pedido das fotos', () async {
    ocr.answer = (_) => const OcrResult(success: false, error: 'modelo');
    await repository.setFiles(photos(12));
    final scan = container.read(receiptScanProvider.notifier);
    await scan.readPhotos();
    await untilPhase(ReceiptScanPhase.error);
    await scan.resume();
    expect(ocr.read, hasLength(10));
    expect(state().photosLeft, 12);
  });

  test('falhar a gravar também termina o pedido', () async {
    await repository.setFiles(photos(2));
    await untilPhase(ReceiptScanPhase.done);
    final blocker = Directory('${directory.path}/receipts.jsonl')..createSync();
    final scan = container.read(receiptScanProvider.notifier);
    await scan.readPhotos();
    expect(state().phase, ReceiptScanPhase.error);
    expect(state().isReadingPhotos, isFalse);
    blocker.deleteSync();
    await repository.setFiles(photos(3));
    await scan.resume();
    expect(ocr.read, ['f0', 'f1']);
    // Tentar novamente é um pedido da pessoa: continua as fotos.
    await scan.retry();
    expect(ocr.read, ['f0', 'f1', 'f2']);
    expect(
      File(blocker.path).readAsLinesSync().where((l) => l.isNotEmpty),
      hasLength(3),
    );
  });
}
