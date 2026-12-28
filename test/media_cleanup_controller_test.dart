import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:livre/app/di/app_module.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/cleanup_period.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/features/cleanup/media_cleanup_builder.dart';
import 'package:livre/features/cleanup/media_cleanup_controller.dart';
import 'package:livre/features/receipts/receipt_scan_controller.dart';

import 'support/fake_storage_channel.dart';
import 'support/media_files.dart';

class _FakeReceiptScan extends ReceiptScanController {
  @override
  ReceiptScanState build() => const ReceiptScanState();
  void emitFound(int found) => state = ReceiptScanState(found: found);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late StorageInventoryRepositoryImpl repository;
  late FakeStorageChannel channel;
  late ProviderContainer container;
  final provider = mediaCleanupProvider(CleanupScope.whatsapp);

  setUp(() {
    directory = Directory.systemTemp.createTempSync('cleanup_controller');
    repository = StorageInventoryRepositoryImpl(storageDirectory: directory);
    channel = FakeStorageChannel()..install();
    container = ProviderContainer(
      overrides: [
        inventoryRepositoryProvider.overrideWithValue(repository),
        clockProvider.overrideWithValue(() => DateTime(2026, 12, 28)),
        receiptScanProvider.overrideWith(_FakeReceiptScan.new),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await repository.flush();
    directory.deleteSync(recursive: true);
  });

  Future<MediaCleanupState> open(List<IndexedFile> files) async {
    await repository.beginScan();
    await repository.stageFiles(files);
    await repository.publishScan();
    container.listen(provider, (_, _) {});
    return container.read(provider.future);
  }

  MediaCleanupState state() => container.read(provider).requireValue;
  MediaCleanupController controller() => container.read(provider.notifier);

  final old = DateTime(2025, 3, 4);

  test('abre no tipo que ocupa mais entre os antigos', () async {
    final opened = await open([
      mediaFile('f', date: old, bytes: 10),
      mediaFile('v', kind: MediaKind.video, date: old, bytes: 20),
      mediaFile(
        'a',
        kind: MediaKind.audio,
        date: DateTime(2026, 12),
        bytes: 99,
      ),
    ]);
    expect(opened.type, CleanupType.videos);
    expect(opened.period, const OlderThanSixMonths());
    expect(opened.typeOrder.first, CleanupType.audio);
    expect(opened.marked, isEmpty);
  });

  test('sem ficheiros antigos abre no que ocupa mais ao todo', () async {
    final opened = await open([
      mediaFile('f', date: DateTime(2026, 12), bytes: 10),
      mediaFile(
        'a',
        kind: MediaKind.audio,
        date: DateTime(2026, 12),
        bytes: 99,
      ),
    ]);
    expect(opened.type, CleanupType.audio);
  });

  test('marcar um mês marca só esse mês e volta a desmarcar', () async {
    await open([
      mediaFile('a', date: old),
      mediaFile('b', date: old),
      mediaFile('c', date: DateTime(2025, 4)),
    ]);
    final march = state().selection.months.first.items;
    controller().toggleAll(march);
    expect(state().marked, {'a', 'b'});
    expect(bytesOf(state().markedItems), 2000000);
    controller().toggle('a');
    controller().toggleAll(march);
    expect(state().marked, {'a', 'b'});
    controller().toggleAll(march);
    expect(state().marked, isEmpty);
  });

  test('mudar de tipo ou de período limpa as marcas', () async {
    await open([
      mediaFile('a', date: old),
      mediaFile('v', kind: MediaKind.video, date: old),
    ]);
    controller().selectType(CleanupType.photos);
    controller().toggle('a');
    controller().choosePeriod(const CalendarYear(2025));
    expect(state().marked, isEmpty);
    controller().toggle('a');
    controller().selectType(CleanupType.videos);
    expect(state().marked, isEmpty);
    expect(state().period, const CalendarYear(2025));
  });

  test('uma foto reconhecida como comprovativo perde a marca', () async {
    await open([mediaFile('a', date: old), mediaFile('b', date: old)]);
    controller()
      ..toggle('a')
      ..toggle('b');
    await repository.saveReceipt(receipt('a', paid: old));
    (container.read(receiptScanProvider.notifier) as _FakeReceiptScan)
        .emitFound(1);
    for (var i = 0; i < 100 && state().marked.length > 1; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(state().type, CleanupType.photos);
    expect(state().marked, {'b'});
  });

  test('os removidos saem e os que falharam continuam marcados', () async {
    await open([mediaFile('a', date: old), mediaFile('b', date: old)]);
    controller()
      ..toggle('a')
      ..toggle('b');
    await repository.removeFiles(['a']);
    await controller().refresh();
    expect(state().marked, {'b'});
  });

  test('sem análise e sem permissão', () async {
    channel.permissions = {'granted': false, 'denied': true};
    container.listen(provider, (_, _) {});
    final opened = await container.read(provider.future);
    expect(opened.isAnalysed, isFalse);
    expect(opened.access.hasAny, isFalse);
  });

  test('não conseguir ler as permissões é um erro', () async {
    channel.permissionsFail = true;
    container.listen(provider, (_, _) {});
    await expectLater(container.read(provider.future), throwsA(anything));
  });

  test('sair do ecrã durante uma actualização não dá erro', () async {
    await repository.setFiles([mediaFile('a', date: old)]);
    final screen = container.listen(provider, (_, _) {});
    await container.read(provider.future);
    final refreshing = controller().refresh();
    screen.close();
    await container.pump();
    await refreshing;
  });

  test('aberto antes da análise, escolhe o tipo quando ela acaba', () async {
    container.listen(provider, (_, _) {});
    await container.read(provider.future);
    await repository.beginScan();
    await repository.stageFiles([mediaFile('f', date: old)]);
    await repository.publishScan();
    await controller().refresh();
    expect(state().type, CleanupType.photos);
    expect(state().typeOrder.first, CleanupType.photos);
  });
}
