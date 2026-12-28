import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:livre/app/di/app_module.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/domain/entities/storage_overview.dart';
import 'package:livre/features/home/home_controller.dart';
import 'package:livre/features/scanner/scan_status_provider.dart';
import 'package:livre/features/scanner/scanner_service.dart';

import 'support/fake_storage_channel.dart';

class _FakeScanner extends ScannerService {
  _FakeScanner(super.repository);
  final controller = StreamController<ScannerStatus>.broadcast(sync: true);

  @override
  Stream<ScannerStatus> get statusStream => controller.stream;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late FakeStorageChannel channel;
  late StorageInventoryRepositoryImpl repository;
  late _FakeScanner scanner;
  late ProviderContainer container;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('home_controller');
    channel = FakeStorageChannel()..install();
    repository = StorageInventoryRepositoryImpl(storageDirectory: directory);
    scanner = _FakeScanner(repository);
    container = ProviderContainer(
      overrides: [
        inventoryRepositoryProvider.overrideWithValue(repository),
        scannerServiceProvider.overrideWithValue(scanner),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await repository.flush();
    directory.deleteSync(recursive: true);
  });

  Future<HomeState> load() => container.read(homeControllerProvider.future);
  HomeState current() => container.read(homeControllerProvider).requireValue;

  Future<void> publishVideo() async {
    await repository.beginScan();
    await repository.stageFiles([
      const IndexedFile(
        id: 'v',
        sourceId: 'mediastore_external',
        contentUri: 'content://media/v',
        sizeBytes: 5 * gb,
        mediaKind: MediaKind.video,
        scanGeneration: 1,
      ),
    ]);
    await repository.publishScan();
  }

  test('mostra o espaço sem nenhuma análise feita', () async {
    final state = await load();
    expect(state.space?.freeBytes, 6 * gb);
    expect(state.space?.totalBytes, 128 * gb);
    expect(state.usage, isEmpty);
  });

  test('usa o armazenamento interno mesmo com um cartão maior', () async {
    channel.volumes = [
      {
        'id': 'external_1',
        'displayName': 'Cartão',
        'totalBytes': 512 * gb,
        'freeBytes': 400 * gb,
        'mounted': true,
        'kind': 'external',
      },
      ...channel.internalVolume(6 * gb),
    ];
    expect((await load()).space?.totalBytes, 128 * gb);
  });

  test('uma falha a ler o espaço não esconde o resto do Início', () async {
    channel.volumesFail = true;
    final state = await load();
    expect(state.space, isNull);
    expect(state.hasMediaAccess, isTrue);
  });

  test('uma capacidade a zero conta como leitura falhada', () async {
    channel.volumes = [
      {...channel.internalVolume(0).single, 'totalBytes': 0},
    ];
    expect((await load()).space, isNull);
  });

  test('aplicações sem acesso ficam por medir e aparecem ao actualizar', () async {
    await publishVideo();
    CategoryUsage apps(HomeState state) => state.usage.singleWhere(
      (entry) => entry.category == UsageCategory.apps,
    );

    expect(apps(await load()).bytes, isNull);
    channel.appsBytes = 30 * gb;
    await container.read(homeControllerProvider.notifier).refresh();
    expect(apps(current()).bytes, 30 * gb);
  });

  test('medir as aplicações não atrasa o resto do Início', () async {
    await publishVideo();
    channel.usageAccess = true;
    final slow = Completer<Object?>();
    channel.onGetApps = () => slow.future;
    CategoryUsage apps() => current().usage.singleWhere(
      (entry) => entry.category == UsageCategory.apps,
    );

    final loading = load();
    while (!container.read(homeControllerProvider).hasValue) {
      await pumpEventQueue();
    }
    expect(current().space?.freeBytes, 6 * gb);
    expect(current().isMeasuringApps, isTrue);
    expect(apps().bytes, isNull);

    slow.complete(30 * gb);
    await loading;
    await pumpEventQueue();
    expect(current().isMeasuringApps, isFalse);
    expect(apps().bytes, 30 * gb);
  }, timeout: const Timeout(Duration(seconds: 20)));

  test('sem permissão não mostra categorias a zero', () async {
    await publishVideo();
    channel.permissions = {'granted': false, 'denied': true, 'limited': false};
    final state = await load();
    expect(state.space, isNotNull);
    expect(state.usage, isEmpty);
    expect(state.hasMediaAccess, isFalse);
    expect(state.limitedAccess, isFalse);
  });

  test('acesso só a parte da média é parcial', () async {
    channel.permissions = {'granted': false, 'denied': false, 'limited': true};
    final state = await load();
    expect(state.limitedAccess, isTrue);
    expect(state.isPartial, isTrue);
  });

  test('no Android 11+ sem acesso total os documentos são parciais', () async {
    channel.permissions = {...channel.permissions, 'apiLevel': 33};
    final notifier = container.read(homeControllerProvider.notifier);
    expect((await load()).isPartial, isTrue);

    channel.allFilesAccess = true;
    await notifier.refresh();
    expect(current().isPartial, isFalse);

    channel
      ..allFilesAccess = false
      ..permissions = {...channel.permissions, 'apiLevel': 29};
    await notifier.refresh();
    expect(current().isPartial, isFalse);
  });

  test('só pede autorização para medir quando o Android a suporta', () async {
    expect((await load()).needsUsageAccess, isTrue);
    final notifier = container.read(homeControllerProvider.notifier);
    channel.usageAccess = true;
    await notifier.refresh();
    expect(current().needsUsageAccess, isFalse);
    channel
      ..usageAccess = false
      ..permissions = {...channel.permissions, 'apiLevel': 24};
    await notifier.refresh();
    expect(current().needsUsageAccess, isFalse);
  });

  test('actualizar lê outra vez o espaço livre', () async {
    await load();
    channel.freeBytes = 20 * gb;
    await container.read(homeControllerProvider.notifier).refresh();
    expect(current().space?.freeBytes, 20 * gb);
  });

  test('com pedidos sobrepostos fica o resultado mais recente', () async {
    final slow = Completer<Object?>();
    final answers = [
      slow.future,
      Future<Object?>.value(channel.internalVolume(20 * gb)),
    ];
    channel.onGetVolumes = () => answers.removeAt(0);

    final first = load();
    await pumpEventQueue();
    await container.read(homeControllerProvider.notifier).refresh();
    expect(current().space?.freeBytes, 20 * gb);

    slow.complete(channel.internalVolume(1 * gb));
    await first;
    await pumpEventQueue();
    expect(current().space?.freeBytes, 20 * gb);
  });

  test('o fim da análise actualiza o Início', () async {
    await load();
    await publishVideo();
    scanner.controller.add(ScannerStatus.completed);
    await pumpEventQueue();
    await container.read(homeControllerProvider.future);
    expect(current().usage, isNotEmpty);
    expect(container.read(scanStatusProvider), ScannerStatus.completed);
  });

  test('uma falha nas permissões aparece como erro e recupera', () async {
    channel.permissionsFail = true;
    await expectLater(load(), throwsA(anything));
    channel.permissionsFail = false;
    await container.read(homeControllerProvider.notifier).refresh();
    expect(current().space?.freeBytes, 6 * gb);
  });
}
