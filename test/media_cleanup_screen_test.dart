import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:livre/app/di/app_module.dart';
import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/domain/entities/receipt_record.dart';
import 'package:livre/features/cleanup/media_cleanup_builder.dart';
import 'package:livre/features/cleanup/media_cleanup_screen.dart';
import 'package:livre/features/receipts/receipt_scan_controller.dart';
import 'package:livre/features/scanner/scan_status_provider.dart';
import 'package:livre/features/scanner/scanner_service.dart';

import 'support/fake_storage_channel.dart';
import 'support/media_files.dart';

/// Inventário só em memória: as escritas reais não avançam em `testWidgets`.
class _MemoryRepository extends StorageInventoryRepositoryImpl {
  _MemoryRepository(this.files, this.records, {this.analysed = true})
    : super(storageDirectory: Directory.systemTemp);
  List<IndexedFile> files;
  final Map<String, ReceiptRecord> records;
  final bool analysed;
  bool fails = false;

  @override
  Future<List<IndexedFile>> publishedFiles() async =>
      fails ? throw 'disco' : files;
  @override
  Map<String, ReceiptRecord> get receipts => records;
  @override
  ReceiptRecord? receiptFor(String id) => records[id];
  @override
  DateTime? get publishedAt => analysed ? DateTime(2026, 12, 28) : null;
  @override
  Future<void> removeFiles(Iterable<String> ids) async {
    final gone = ids.toSet();
    files = files.where((file) => !gone.contains(file.id)).toList();
  }

  @override
  Future<void> setPaymentDate(String id, DateTime date) async =>
      records[id] = receipt(id, paid: date, corrected: true);
}

class _FakeReceiptScan extends ReceiptScanController {
  _FakeReceiptScan(this.value);
  final ReceiptScanState value;
  static int retries = 0;
  static int readPhotosCalls = 0;
  static int stopPhotosCalls = 0;
  @override
  ReceiptScanState build() => value;
  @override
  Future<void> retry() async => retries++;
  @override
  Future<void> readPhotos() async => readPhotosCalls++;
  @override
  void stopPhotos() => stopPhotosCalls++;
}

class _FakeStatus extends ScanStatusNotifier {
  _FakeStatus(this.value);
  final ScannerStatus value;
  @override
  ScannerStatus build() => value;
}

List<IndexedFile> _files() => [
  for (var month = 1; month <= 3; month++)
    for (var i = 0; i < 2; i++)
      mediaFile(
        'd$month$i',
        kind: MediaKind.document,
        name: 'd$month$i.pdf',
        date: DateTime(2025, month, 5 + i),
      ),
  mediaFile(
    'novo',
    kind: MediaKind.document,
    name: 'novo.pdf',
    date: DateTime(2026, 12),
  ),
  mediaFile('foto', date: DateTime(2025, 2), bytes: 1000),
];

void main() {
  late FakeStorageChannel channel;
  late _MemoryRepository repository;
  late List<(String, Object?)> opened;

  setUp(() {
    opened = [];
    _FakeReceiptScan.retries = 0;
    _FakeReceiptScan.readPhotosCalls = 0;
    _FakeReceiptScan.stopPhotosCalls = 0;
  });

  Future<void> pump(
    WidgetTester tester, {
    List<IndexedFile>? files,
    Map<String, ReceiptRecord>? records,
    bool analysed = true,
    CleanupScope scope = CleanupScope.whatsapp,
    ReceiptScanState scan = const ReceiptScanState(),
    ScannerStatus status = ScannerStatus.idle,
    Map<String, Object>? permissions,
    bool fails = false,
    double textScale = 1,
    double height = 2400,
  }) async {
    channel = FakeStorageChannel()..install();
    if (permissions != null) channel.permissions = permissions;
    repository = _MemoryRepository(
      files ?? _files(),
      records ?? {},
      analysed: analysed,
    )..fails = fails;
    tester.view.physicalSize = Size(360, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => MediaCleanupScreen(scope: scope),
        ),
        for (final path in [
          '/review/context',
          '/whatsapp/folders',
          '/permissions',
          '/classification',
          '/cleanup-report',
        ])
          GoRoute(
            path: path,
            builder: (_, state) {
              opened.add((path, state.extra));
              return Scaffold(body: Text('rota $path'));
            },
          ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          inventoryRepositoryProvider.overrideWithValue(repository),
          clockProvider.overrideWithValue(() => DateTime(2026, 12, 28)),
          receiptScanProvider.overrideWith(() => _FakeReceiptScan(scan)),
          scanStatusProvider.overrideWith(() => _FakeStatus(status)),
        ],
        child: MaterialApp.router(
          theme: AppTheme.warm(),
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).first);
    await tester.tap(find.text(text).first);
    await tester.pumpAndSettle();
  }

  Finder markAll(int count, String month) =>
      find.bySemanticsLabel('Marcar todos os $count de $month');

  Future<void> markMonth(WidgetTester tester, String month) async {
    await tester.tap(markAll(2, month));
    await tester.pumpAndSettle();
  }

  testWidgets('mostra os antigos, do mais velho para o mais novo', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('6 MB'), findsOneWidget);
    expect(find.text('6 documentos com mais de 6 meses'), findsOneWidget);
    expect(find.text('novo.pdf'), findsNothing);
    final january = tester.getTopLeft(find.text('Janeiro de 2025')).dy;
    final march = tester.getTopLeft(find.text('Março de 2025')).dy;
    expect(january, lessThan(march));
    expect(find.text('Rever'), findsNothing);
  });

  testWidgets('marcar, rever e enviar para a Reciclagem', (tester) async {
    await pump(tester);
    await markMonth(tester, 'Janeiro de 2025');
    await markMonth(tester, 'Fevereiro de 2025');
    expect(find.text('4 marcados · 4 MB'), findsOneWidget);
    await tap(tester, 'Rever');
    expect(
      find.text('Janeiro a Fevereiro de 2025: 4 documentos, 4 MB'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Vão para a Reciclagem. O espaço só fica livre quando a esvaziares.',
      ),
      findsOneWidget,
    );
    await tap(tester, 'Mover para a Reciclagem');
    expect(channel.requests.single.$1, 'trashUris');
    expect(find.text('Movidos para a Reciclagem'), findsOneWidget);
    expect(find.textContaining('libert'), findsNothing);
    await tap(tester, 'Concluir');
    expect(find.text('Janeiro de 2025'), findsNothing);
    expect(find.text('2 documentos com mais de 6 meses'), findsOneWidget);
  });

  testWidgets('apagar de vez só depois da segunda confirmação', (tester) async {
    await pump(tester);
    await markMonth(tester, 'Janeiro de 2025');
    await tap(tester, 'Rever');
    await tap(tester, 'Apagar de vez');
    expect(find.text('Apagar de vez?'), findsOneWidget);
    expect(
      find.text('2 documentos, 2 MB. Não há forma de os recuperar.'),
      findsOneWidget,
    );
    expect(channel.requests, isEmpty);
    await tester.tap(find.widgetWithText(TextButton, 'Cancelar').last);
    await tester.pumpAndSettle();
    expect(channel.requests, isEmpty);
    await tap(tester, 'Apagar de vez');
    await tester.tap(find.widgetWithText(FilledButton, 'Apagar de vez').last);
    await tester.pumpAndSettle();
    expect(channel.requests.single.$1, 'deleteUrisPermanently');
    expect(find.text('Apagados'), findsOneWidget);
  });

  testWidgets('diz quantos não aceitam Reciclagem e confirma outra vez', (
    tester,
  ) async {
    await pump(
      tester,
      files: [
        for (final file in _files())
          file.id == 'd10'
              ? file.copyWith(contentUri: 'file:///storage/emulated/0/d10')
              : file,
      ],
    );
    await markMonth(tester, 'Janeiro de 2025');
    await tap(tester, 'Rever');
    expect(
      find.text(
        '1 destes ficheiros não pode ir para a Reciclagem e é apagado de vez.',
      ),
      findsOneWidget,
    );
    await tap(tester, 'Continuar');
    expect(channel.requests, isEmpty);
    expect(find.text('Apagar de vez?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Apagar de vez').last);
    await tester.pumpAndSettle();
    expect(channel.requests.map((r) => r.$1), [
      'trashUris',
      'deleteSharedFiles',
    ]);
  });

  testWidgets('quando o Android não deixa apagar, explica e não apaga', (
    tester,
  ) async {
    await pump(tester);
    for (final id in ['d10', 'd11']) {
      channel.targets['content://media/external/images/media/$id'] = {
        'kind': 'unsupported',
      };
    }
    await markMonth(tester, 'Janeiro de 2025');
    await tap(tester, 'Rever');
    expect(
      find.text(
        'Este telefone não me deixa apagar 2 destes ficheiros. Apaga-os na '
        'galeria ou no WhatsApp.',
      ),
      findsOneWidget,
    );
    expect(find.text('Mover para a Reciclagem'), findsNothing);
    expect(find.text('Apagar de vez'), findsNothing);
  });

  testWidgets('retirar um ficheiro mantém a revisão aberta', (tester) async {
    await pump(tester);
    await markMonth(tester, 'Janeiro de 2025');
    await tap(tester, 'Rever');
    await tap(tester, 'Ver os 2 ficheiros');
    await tester.tap(find.byTooltip('Retirar d10.pdf'));
    await tester.pumpAndSettle();
    expect(find.text('Janeiro de 2025: 1 documento, 1 MB'), findsOneWidget);
    await tap(tester, 'Cancelar');
    expect(find.text('1 marcado · 1 MB'), findsOneWidget);
  });

  testWidgets('cancelar no Android mantém as marcas', (tester) async {
    await pump(tester);
    channel.dialogAnswers.add(false);
    await markMonth(tester, 'Janeiro de 2025');
    await tap(tester, 'Rever');
    await tap(tester, 'Mover para a Reciclagem');
    expect(find.text('Cancelado. Nada foi apagado.'), findsOneWidget);
    await tap(tester, 'Concluir');
    expect(find.text('2 marcados · 2 MB'), findsOneWidget);
  });

  testWidgets('resultado parcial diz quantos ficaram', (tester) async {
    await pump(
      tester,
      files: [
        for (final file in _files())
          file.copyWith(contentUri: 'file:///storage/emulated/0/${file.id}'),
      ],
    );
    channel.deleteFails.add('file:///storage/emulated/0/d10');
    await markMonth(tester, 'Janeiro de 2025');
    await tap(tester, 'Rever');
    await tap(tester, 'Apagar de vez');
    await tester.tap(find.widgetWithText(FilledButton, 'Apagar de vez').last);
    await tester.pumpAndSettle();
    expect(find.text('Apaguei 1 de 2'), findsOneWidget);
    expect(find.text('1 continua no telefone e fica marcado.'), findsOneWidget);
    await tap(tester, 'Concluir');
    expect(find.text('1 marcado · 1 MB'), findsOneWidget);
  });

  testWidgets('uma falha permite tentar novamente', (tester) async {
    await pump(tester);
    channel.dialogLaunches = false;
    await markMonth(tester, 'Janeiro de 2025');
    await tap(tester, 'Rever');
    await tap(tester, 'Mover para a Reciclagem');
    expect(find.text('Nada foi apagado'), findsOneWidget);
    await tap(tester, 'Tentar novamente');
    expect(find.text('Rever selecção'), findsOneWidget);
  });

  testWidgets('tentar novamente não repõe o ficheiro retirado', (tester) async {
    await pump(tester);
    channel.dialogLaunches = false;
    await markMonth(tester, 'Janeiro de 2025');
    await tap(tester, 'Rever');
    await tap(tester, 'Ver os 2 ficheiros');
    await tester.tap(find.byTooltip('Retirar d10.pdf'));
    await tester.pumpAndSettle();
    await tap(tester, 'Mover para a Reciclagem');
    channel.dialogLaunches = true;
    await tap(tester, 'Tentar novamente');
    expect(find.text('Janeiro de 2025: 1 documento, 1 MB'), findsOneWidget);
    await tap(tester, 'Mover para a Reciclagem');
    expect(channel.requests.last.$2.single, endsWith('/d11'));
    await tap(tester, 'Concluir');
    expect(find.text('d10.pdf'), findsOneWidget);
  });

  testWidgets('dois toques em Rever abrem uma só folha', (tester) async {
    await pump(tester);
    await markMonth(tester, 'Janeiro de 2025');
    channel.resolveDelay = const Duration(seconds: 2);
    await tester.tap(find.text('Rever'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Rever'), findsNothing);
    await tester.tap(find.text('A preparar…'));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(
      channel.calls.where((call) => call == 'resolveRemovalTargets'),
      hasLength(1),
    );
  });

  testWidgets('escolher os meses filtra a lista', (tester) async {
    await pump(tester);
    await tap(tester, 'Escolher meses');
    Future<void> choose(String label, String value) async {
      await tester.tap(find.bySemanticsLabel(RegExp('^$label')).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(value).last);
      await tester.pumpAndSettle();
    }

    await choose('Mês inicial', 'Março');
    await choose('Mês final', 'Fevereiro');
    await choose('Ano final', '2025');
    expect(find.text('O início é depois do fim'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Ver'))
          .enabled,
      isFalse,
    );
    await choose('Mês inicial', 'Fevereiro');
    await tap(tester, 'Ver');
    expect(find.text('2 documentos em Fevereiro de 2025'), findsOneWidget);
    expect(find.text('Janeiro de 2025'), findsNothing);
  });

  testWidgets('avisa quando o período inclui recentes', (tester) async {
    await pump(tester);
    await tap(tester, 'Este ano');
    expect(find.text('1 tem menos de 6 meses'), findsOneWidget);
  });

  testWidgets('um período vazio diz o que há noutras datas', (tester) async {
    await pump(
      tester,
      files: [mediaFile('v', kind: MediaKind.video, date: DateTime(2026, 12))],
    );
    expect(find.text('Sem vídeos com mais de 6 meses'), findsOneWidget);
    expect(find.text('Há 1 vídeo de outras datas, 1 MB.'), findsOneWidget);
  });

  testWidgets('sem data fica no fim e fora do total', (tester) async {
    await pump(
      tester,
      files: [
        mediaFile('a', date: DateTime(2025)),
        mediaFile('b'),
      ],
    );
    expect(find.text('1 foto com mais de 6 meses'), findsOneWidget);
    expect(find.text('Sem data'), findsOneWidget);
    expect(
      find.text('Não sei de quando são. Não contam para o total do período.'),
      findsOneWidget,
    );
  });

  testWidgets('todos os comprovativos mostram a pasta e a data aproximada', (
    tester,
  ) async {
    await pump(
      tester,
      scope: CleanupScope.allReceipts,
      files: [
        mediaFile('w', date: DateTime(2025, 2, 3)),
        mediaFile('x', path: 'Download/', date: DateTime(2025, 2, 3)),
      ],
      records: {
        'w': receipt('w'),
        'x': receipt('x', paid: DateTime(2024, 5, 1)),
      },
    );
    expect(find.text('Comprovativos'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNWidgets(4));
    expect(find.text('1 MB · 01/05/2024 · Download'), findsOneWidget);
    expect(
      find.text('1 MB · 03/02/2025, data aproximada · WhatsApp'),
      findsOneWidget,
    );
  });

  testWidgets('tocar no ficheiro abre a revisão um a um', (tester) async {
    await pump(tester);
    await tester.tap(find.bySemanticsLabel(RegExp('^Abrir d11.pdf')));
    await tester.pumpAndSettle();
    final (path, extra) = opened.first;
    expect(path, '/review/context');
    expect((extra! as Map)['startIndex'], 1);
    expect((extra as Map)['fileIds'], hasLength(6));
  });

  testWidgets('num documento pode indicar que é um comprovativo', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Acções de d10.pdf'));
    await tester.pumpAndSettle();
    expect(find.text('Identificar comprovativo'), findsOneWidget);
    await tap(tester, 'Indicar data do pagamento');
    await tap(tester, 'Guardar');
    expect(repository.records['d10']?.isReceipt, isTrue);
    expect(find.text('d10.pdf'), findsNothing);
  });

  testWidgets('mostra o progresso do reconhecimento', (tester) async {
    const running = ReceiptScanState(
      phase: ReceiptScanPhase.running,
      done: 120,
      total: 640,
      unread: 12,
    );
    await pump(tester, scan: running);
    expect(find.text('Ainda há comprovativos por reconhecer'), findsOneWidget);
    await tap(tester, 'Comprovativos');
    expect(find.text('A reconhecer comprovativos: 120 de 640'), findsOneWidget);
    expect(find.text('Continua enquanto a app estiver aberta'), findsOneWidget);
    expect(find.text('12 ficheiros não foram lidos'), findsOneWidget);
    expect(
      find.text('Ainda não encontrei comprovativos do WhatsApp'),
      findsOneWidget,
    );
  });

  testWidgets('se o reconhecimento parar, permite recomeçar', (tester) async {
    await pump(
      tester,
      scan: const ReceiptScanState(phase: ReceiptScanPhase.error),
    );
    await tap(tester, 'Comprovativos');
    expect(find.text('Não consegui continuar a reconhecer'), findsOneWidget);
    await tap(tester, 'Tentar novamente');
    expect(_FakeReceiptScan.retries, 1);
  });

  testWidgets('na primeira análise não oferece analisar outra vez', (
    tester,
  ) async {
    await pump(
      tester,
      analysed: false,
      files: [],
      status: ScannerStatus.scanning,
    );
    expect(
      find.text('A analisar. Os totais ainda podem subir.'),
      findsOneWidget,
    );
    expect(find.text('Ainda não analisei o telefone'), findsNothing);
    expect(find.text('Analisar'), findsNothing);
  });

  testWidgets('sem análise, sem acesso, a analisar e com erro', (tester) async {
    await pump(tester, analysed: false, files: []);
    expect(find.text('Ainda não analisei o telefone'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await pump(tester, permissions: {'granted': false, 'denied': true});
    expect(
      find.text('Não consigo ver os ficheiros do WhatsApp'),
      findsOneWidget,
    );
    await tap(tester, 'Autorizar');
    expect(opened.last.$1, '/permissions');

    await tester.pumpWidget(const SizedBox());
    await pump(tester, status: ScannerStatus.scanning);
    expect(
      find.text('A analisar. Os totais ainda podem subir.'),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox());
    await pump(tester, fails: true);
    expect(find.text('Não foi possível abrir o WhatsApp'), findsOneWidget);
    repository.fails = false;
    await tap(tester, 'Tentar novamente');
    expect(find.text('Janeiro de 2025'), findsOneWidget);
  });

  testWidgets('acesso parcial avisa que os valores são parciais', (
    tester,
  ) async {
    await pump(tester, permissions: {'granted': false, 'denied': false});
    expect(
      find.text('Valores parciais: só contam os ficheiros a que tenho acesso'),
      findsOneWidget,
    );
  });

  testWidgets('cabe em 360 dp com texto a 200%', (tester) async {
    await pump(tester, textScale: 2, height: 720);
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('Janeiro de 2025'), 200);
    await tester.ensureVisible(markAll(2, 'Janeiro de 2025'));
    await tester.pumpAndSettle();
    await markMonth(tester, 'Janeiro de 2025');
    await tap(tester, 'Rever');
    expect(tester.takeException(), isNull);
    expect(find.text('Mover para a Reciclagem'), findsOneWidget);
  });

  testWidgets('fotos em grelha: marcar e abrir são alvos separados', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(tester, files: [mediaFile('foto', date: DateTime(2025, 2))]);
    await tester.tap(find.bySemanticsLabel(RegExp('^Marcar foto.jpg')));
    await tester.pumpAndSettle();
    expect(find.text('1 marcado · 1 MB'), findsOneWidget);
    expect(opened, isEmpty);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  testWidgets('mostra botão Procurar nas fotos quando há fotos por ler', (
    tester,
  ) async {
    await pump(
      tester,
      scope: CleanupScope.allReceipts,
      scan: const ReceiptScanState(photosLeft: 44000),
    );
    expect(
      find.text('44000 fotos por ler. Pode demorar e gastar bateria.'),
      findsOneWidget,
    );
    expect(find.text('Procurar nas fotos'), findsOneWidget);
  });

  testWidgets('tocar Procurar nas fotos chama readPhotos', (tester) async {
    await pump(
      tester,
      scope: CleanupScope.allReceipts,
      scan: const ReceiptScanState(photosLeft: 3),
    );
    await tap(tester, 'Procurar nas fotos');
    expect(_FakeReceiptScan.readPhotosCalls, 1);
  });

  testWidgets('mostra botão Parar quando a ler fotos', (tester) async {
    await pump(
      tester,
      scope: CleanupScope.allReceipts,
      scan: const ReceiptScanState(
        photosLeft: 44000,
        isReadingPhotos: true,
        phase: ReceiptScanPhase.running,
        done: 120,
        total: 44000,
      ),
    );
    expect(
      find.text('A reconhecer comprovativos: 120 de 44000'),
      findsOneWidget,
    );
    expect(find.text('Parar'), findsOneWidget);
  });

  testWidgets('tocar Parar chama stopPhotos', (tester) async {
    await pump(
      tester,
      scope: CleanupScope.allReceipts,
      scan: const ReceiptScanState(
        photosLeft: 3,
        isReadingPhotos: true,
        phase: ReceiptScanPhase.running,
      ),
    );
    await tap(tester, 'Parar');
    expect(_FakeReceiptScan.stopPhotosCalls, 1);
  });

  testWidgets('fora de Comprovativos não fala das fotos por ler', (
    tester,
  ) async {
    await pump(tester, scan: const ReceiptScanState(photosLeft: 44000));
    expect(find.textContaining('por ler'), findsNothing);
    await tap(tester, 'Comprovativos');
    expect(find.text('Procurar nas fotos'), findsOneWidget);
  });

  testWidgets('uma só foto por ler, a 200%', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(
      tester,
      scope: CleanupScope.allReceipts,
      scan: const ReceiptScanState(photosLeft: 1),
      textScale: 2,
      height: 1400,
    );
    expect(
      find.text('1 foto por ler. Pode demorar e gastar bateria.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    handle.dispose();
  });
}
