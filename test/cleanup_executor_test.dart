import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/features/cleanup/cleanup_executor.dart';
import 'package:livre/features/cleanup/cleanup_report_store.dart';

import 'support/fake_storage_channel.dart';
import 'support/media_files.dart';

IndexedFile _shared(String id) =>
    mediaFile(id).copyWith(contentUri: 'file:///storage/emulated/0/$id');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late StorageInventoryRepositoryImpl repository;
  late FakeStorageChannel channel;
  late CleanupExecutor executor;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('executor');
    repository = StorageInventoryRepositoryImpl(storageDirectory: directory);
    channel = FakeStorageChannel()..install();
    executor = CleanupExecutor(
      repository: repository,
      responseTimeout: const Duration(milliseconds: 200),
    );
    CleanupReportStore.shared.clearHistory();
  });

  tearDown(() async {
    await repository.flush();
    directory.deleteSync(recursive: true);
  });

  Future<CleanupOutcome> run(
    List<IndexedFile> files, {
    bool permanent = false,
  }) async {
    await repository.setFiles(files);
    final plan = await executor.plan(files);
    return executor.run(plan, permanent: permanent, source: 'Teste');
  }

  Future<List<String>> left() async => [
    for (final file in await repository.queryFiles()) file.id,
  ];

  test('por omissão vai para a Reciclagem', () async {
    final outcome = await run([mediaFile('a'), mediaFile('b')]);
    expect(channel.requests.map((r) => r.$1), ['trashUris']);
    expect(outcome.removedIds, {'a', 'b'});
    expect(outcome.trashedCount, 2);
    expect(await left(), isEmpty);
    final operation = CleanupReportStore.shared.lastOperation!;
    expect((operation.method, operation.itemCount), ('trash', 2));
  });

  test('apagar de vez usa o pedido próprio', () async {
    final outcome = await run([mediaFile('a')], permanent: true);
    expect(channel.requests.map((r) => r.$1), ['deleteUrisPermanently']);
    expect(outcome.trashedCount, 0);
    expect(CleanupReportStore.shared.lastOperation!.method, 'delete');
  });

  test(
    'um ficheiro partilhado que está na galeria vai para a Reciclagem',
    () async {
      channel.targets['file:///storage/emulated/0/f'] = {
        'kind': 'media',
        'target': 'content://media/external/images/media/77',
      };
      final outcome = await run([_shared('f')]);
      final (method, uris) = channel.requests.single;
      expect(method, 'trashUris');
      expect(uris, ['content://media/external/images/media/77']);
      expect(outcome.removedIds, {'f'});
    },
  );

  test('o plano separa o que só pode ser apagado de vez', () async {
    channel.targets['content://media/external/images/media/sumiu'] = {
      'kind': 'missing',
    };
    channel.targets['content://media/external/images/media/x'] = {
      'kind': 'unsupported',
    };
    final files = [
      mediaFile('a'),
      _shared('pdf'),
      mediaFile('sumiu'),
      mediaFile('x'),
    ];
    await repository.setFiles(files);
    final plan = await executor.plan(files);
    expect(plan.recyclable.map((f) => f.id), ['a']);
    expect(plan.permanentOnly.map((f) => f.id), ['pdf']);
    expect(plan.missing.map((f) => f.id), ['sumiu']);
    expect(plan.unsupported.map((f) => f.id), ['x']);

    final outcome = await executor.run(plan, permanent: false, source: 'T');
    expect(outcome.removedIds, {'a', 'pdf'});
    expect(outcome.failedCount, 0);
    // O que já não existe sai do índice sem contar como apagado.
    expect(await left(), ['x']);
  });

  test(
    'cancelar no Android não apaga nada, nem os ficheiros directos',
    () async {
      channel.dialogAnswers.add(false);
      final outcome = await run([mediaFile('a'), _shared('pdf')]);
      expect(outcome.isCancelled, isTrue);
      expect(outcome.removedIds, isEmpty);
      expect(channel.requests.map((r) => r.$1), ['trashUris']);
      expect(await left(), hasLength(2));
    },
  );

  test('mais de 500 seguem em lotes e cancelar pára os seguintes', () async {
    channel.dialogAnswers.addAll([true, false]);
    final outcome = await run([
      for (var i = 0; i < 1200; i++) mediaFile('f$i'),
    ]);
    expect(channel.requests.map((r) => r.$2.length), [500, 500]);
    expect(outcome.removedIds, hasLength(500));
    expect(outcome.isCancelled, isFalse);
    expect(outcome.failedCount, 700);
    expect(await left(), hasLength(700));
  });

  test('só sai da lista o que o Android confirmou', () async {
    channel.deleteFails.add('file:///storage/emulated/0/b');
    final outcome = await run([_shared('a'), _shared('b')]);
    expect(outcome.removedIds, {'a'});
    expect(outcome.failedCount, 1);
    expect(await left(), ['b']);
    expect(CleanupReportStore.shared.lastOperation!.success, isFalse);
  });

  test('sem diálogo ou sem resposta, nada sai da lista', () async {
    channel.dialogLaunches = false;
    expect((await run([mediaFile('a')])).removedIds, isEmpty);
    channel
      ..dialogLaunches = true
      ..dialogResponds = false;
    final outcome = await run([mediaFile('a')]);
    expect(outcome.removedIds, isEmpty);
    expect(outcome.failedCount, 1);
    expect(outcome.isCancelled, isFalse);
    expect(await left(), ['a']);
  });

  test(
    'uma falha a apagar directamente não perde o que já foi feito',
    () async {
      channel.deleteThrows = true;
      final outcome = await run([mediaFile('a'), _shared('b')]);
      expect(outcome.removedIds, {'a'});
      expect(outcome.failedCount, 1);
    },
  );

  test('com o diálogo aberto, espera pela resposta mesmo tardia', () async {
    final binding = TestWidgetsFlutterBinding.instance
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    addTearDown(
      () => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
    );
    channel.dialogDelay = const Duration(milliseconds: 600);
    final outcome = await run([mediaFile('a')]);
    expect(outcome.removedIds, {'a'});
  });

  test('a eliminação directa também segue em lotes', () async {
    final outcome = await run([for (var i = 0; i < 700; i++) _shared('f$i')]);
    expect(channel.requests.map((r) => r.$2.length), [500, 200]);
    expect(outcome.removedIds, hasLength(700));
  });

  test('o registo de comprovativo sai com o ficheiro', () async {
    await repository.saveReceipt(receipt('a', paid: DateTime(2024)));
    await run([mediaFile('a')]);
    expect(repository.receiptFor('a'), isNull);
  });
}
